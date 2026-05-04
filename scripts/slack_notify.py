"""
Helper pour les notifications Slack avec approval workflow.

Pattern : envoie un message Slack avec deux boutons (Approve / Reject).
La réponse de l'utilisateur trigger un nouveau workflow (via Slack Webhook).

Phase 7 : version simplifiée avec mention seulement.
Phase 8 : full Slack interactive flow avec block_kit + slash commands.
"""

from __future__ import annotations

import logging
import os
from typing import Any

import requests

logger = logging.getLogger(__name__)


def send_deploy_request(
    webhook_url: str,
    tag: str,
    commit_sha: str,
    commit_author: str,
    changelog_summary: str,
    *,
    mention_users: list[str] | None = None,
) -> bool:
    """
    Envoie une notification Slack pour demander approval avant un deploy PROD.

    Args:
        webhook_url: Slack webhook URL
        tag: Version tag (ex: v1.2.3)
        commit_sha: SHA du commit
        commit_author: GitHub username
        changelog_summary: Résumé du changelog
        mention_users: Liste de user IDs Slack à mentionner (ex: ["U12345"])

    Returns:
        True si le message a été envoyé avec succès, False sinon.
    """
    mentions = " ".join(f"<@{uid}>" for uid in (mention_users or []))

    payload = {
        "text": f"🚀 Deploy approval requested: {tag}",
        "blocks": [
            {
                "type": "header",
                "text": {"type": "plain_text", "text": f"🚀 PROD Deploy Approval — {tag}"},
            },
            {
                "type": "section",
                "fields": [
                    {"type": "mrkdwn", "text": f"*Tag:*\n`{tag}`"},
                    {"type": "mrkdwn", "text": f"*Author:*\n@{commit_author}"},
                    {"type": "mrkdwn", "text": f"*Commit:*\n`{commit_sha[:7]}`"},
                ],
            },
            {
                "type": "section",
                "text": {
                    "type": "mrkdwn",
                    "text": f"*Changelog:*\n{changelog_summary}",
                },
            },
            {
                "type": "section",
                "text": {
                    "type": "mrkdwn",
                    "text": (
                        f"*Action requise:* {mentions}\n\n"
                        "Approuver dans GitHub Environments → production → "
                        "Required reviewers."
                    ),
                },
            },
            {
                "type": "actions",
                "elements": [
                    {
                        "type": "button",
                        "text": {"type": "plain_text", "text": "📊 Voir la PR"},
                        "url": f"https://github.com/Stefen-Taime/mcs-data-platform/releases/tag/{tag}",
                    },
                    {
                        "type": "button",
                        "text": {"type": "plain_text", "text": "🚀 Approve in GitHub"},
                        "url": (
                            "https://github.com/Stefen-Taime/mcs-data-platform/"
                            "actions/workflows/astro_deploy_prod.yml"
                        ),
                        "style": "primary",
                    },
                ],
            },
        ],
    }

    try:
        response = requests.post(webhook_url, json=payload, timeout=10)
        response.raise_for_status()
        return True
    except requests.RequestException as exc:
        logger.error("Failed to send Slack approval request : %s", exc)
        return False


def send_deploy_complete(
    webhook_url: str,
    tag: str,
    deployment_environment: str,
    success: bool,
    *,
    duration_seconds: int | None = None,
    mention_users: list[str] | None = None,
) -> bool:
    """Notifie la fin d'un deploy."""
    emoji = "✅" if success else "❌"
    status = "succeeded" if success else "failed"

    duration_str = (
        f"{duration_seconds // 60}m {duration_seconds % 60}s"
        if duration_seconds
        else "unknown"
    )

    mentions = " ".join(f"<@{uid}>" for uid in (mention_users or []))
    mention_block = f"\n{mentions}" if mentions else ""

    payload = {
        "text": f"{emoji} Deploy {tag} to {deployment_environment} {status}",
        "blocks": [
            {
                "type": "section",
                "text": {
                    "type": "mrkdwn",
                    "text": (
                        f"{emoji} *Deploy {tag} to {deployment_environment}*\n"
                        f"Status: `{status}`\n"
                        f"Duration: `{duration_str}`{mention_block}"
                    ),
                },
            },
        ],
    }

    try:
        response = requests.post(webhook_url, json=payload, timeout=10)
        response.raise_for_status()
        return True
    except requests.RequestException as exc:
        logger.error("Failed to send Slack notif : %s", exc)
        return False


# CLI helper pour usage dans GitHub Actions
if __name__ == "__main__":
    import argparse

    parser = argparse.ArgumentParser()
    sub = parser.add_subparsers(dest="command")

    request_parser = sub.add_parser("request", help="Envoie demande d'approval")
    request_parser.add_argument("--tag", required=True)
    request_parser.add_argument("--sha", required=True)
    request_parser.add_argument("--author", required=True)
    request_parser.add_argument("--changelog", required=True)

    complete_parser = sub.add_parser("complete", help="Notifie fin de deploy")
    complete_parser.add_argument("--tag", required=True)
    complete_parser.add_argument("--env", required=True)
    complete_parser.add_argument("--success", required=True, choices=["true", "false"])
    complete_parser.add_argument("--duration", type=int)

    args = parser.parse_args()

    webhook = os.environ.get("SLACK_WEBHOOK_URL")
    if not webhook:
        print("SLACK_WEBHOOK_URL not set, skipping notification")
        raise SystemExit(0)

    if args.command == "request":
        ok = send_deploy_request(
            webhook,
            tag=args.tag,
            commit_sha=args.sha,
            commit_author=args.author,
            changelog_summary=args.changelog,
        )
    elif args.command == "complete":
        ok = send_deploy_complete(
            webhook,
            tag=args.tag,
            deployment_environment=args.env,
            success=args.success == "true",
            duration_seconds=args.duration,
        )
    else:
        parser.print_help()
        raise SystemExit(1)

    raise SystemExit(0 if ok else 1)
