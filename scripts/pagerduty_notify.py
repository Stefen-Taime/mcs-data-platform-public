"""
Helper PagerDuty pour l'escalation des incidents critiques.

Utilise PagerDuty Events API v2 (https://developer.pagerduty.com/api-reference/).

Pattern :
- Slack pour les alerts régulières (équipe data sur l'horaire)
- PagerDuty pour les incidents PROD critiques en dehors heures de bureau

Trigger PagerDuty :
- Smoke tests post-deploy : 2+ critical fails
- Snowflake budget : > 100% du budget mensuel (ERROR level)
- Auto-rollback en PROD

Slack only :
- DAG failure normale (retry va probablement résoudre)
- Anomaly detection Elementary (warning)
- Drift QA ↔ PROD
"""

from __future__ import annotations

import logging
import os
import socket
from typing import Any

import requests

logger = logging.getLogger(__name__)

PAGERDUTY_EVENTS_URL = "https://events.pagerduty.com/v2/enqueue"


def trigger_incident(
    routing_key: str,
    summary: str,
    severity: str = "error",
    *,
    component: str | None = None,
    custom_details: dict[str, Any] | None = None,
    dedup_key: str | None = None,
) -> str | None:
    """
    Trigger un incident PagerDuty via Events API v2.

    Args:
        routing_key: Integration Key de PagerDuty (1 par service)
        summary: Description courte de l'incident (< 1024 chars)
        severity: critical | error | warning | info
        component: Composant impacté (ex: "MCS_PROD_DWH.MRT")
        custom_details: Dict avec context (sera affiché dans la PagerDuty UI)
        dedup_key: Si fourni, dedup les alerts identiques pendant qu'elles sont open

    Returns:
        dedup_key de l'incident créé, None si erreur.
    """
    if not routing_key:
        logger.warning("PagerDuty routing_key not set, skipping incident trigger")
        return None

    payload = {
        "routing_key": routing_key,
        "event_action": "trigger",
        "payload": {
            "summary": summary[:1024],  # PagerDuty limit
            "source": socket.gethostname(),
            "severity": severity,
            "custom_details": custom_details or {},
        },
    }

    if component:
        payload["payload"]["component"] = component

    if dedup_key:
        payload["dedup_key"] = dedup_key

    try:
        response = requests.post(PAGERDUTY_EVENTS_URL, json=payload, timeout=10)
        response.raise_for_status()
        result = response.json()
        logger.info("✅ PagerDuty incident triggered : %s", result.get("dedup_key"))
        return result.get("dedup_key")

    except requests.RequestException as exc:
        logger.exception("❌ Failed to trigger PagerDuty incident : %s", exc)
        return None


def resolve_incident(routing_key: str, dedup_key: str) -> bool:
    """
    Resolve un incident PagerDuty (auto-close).

    Pattern : quand un smoke test refait PASS après avoir fail, on resolve
    l'incident automatiquement pour éviter le bruit de "is it fixed yet?".
    """
    if not routing_key or not dedup_key:
        return False

    payload = {
        "routing_key": routing_key,
        "event_action": "resolve",
        "dedup_key": dedup_key,
    }

    try:
        response = requests.post(PAGERDUTY_EVENTS_URL, json=payload, timeout=10)
        response.raise_for_status()
        logger.info("✅ PagerDuty incident resolved : %s", dedup_key)
        return True
    except requests.RequestException as exc:
        logger.exception("❌ Failed to resolve PagerDuty incident : %s", exc)
        return False


def get_routing_key() -> str | None:
    """Récupère la routing key depuis l'env (Astro Secret Manager)."""
    return os.environ.get("PAGERDUTY_ROUTING_KEY")


# =============================================================================
# Convenience functions pour les use cases courants
# =============================================================================

def alert_smoke_test_failure(critical_fails: list[str], **details: Any) -> str | None:
    """Trigger PagerDuty pour 2+ critical smoke test fails."""
    return trigger_incident(
        routing_key=get_routing_key() or "",
        summary=f"🚨 PROD smoke tests failed : {', '.join(critical_fails)}",
        severity="critical",
        component="MCS_PROD_DWH",
        custom_details={
            "failed_tests": critical_fails,
            "auto_rollback_triggered": True,
            **details,
        },
        dedup_key=f"smoke_test_failure_{','.join(sorted(critical_fails))}",
    )


def alert_budget_exceeded(warehouse: str, credits_used: float, budget: float) -> str | None:
    """Trigger PagerDuty pour warehouse au-dessus de 100% du budget."""
    pct = (credits_used / budget * 100) if budget > 0 else 0
    return trigger_incident(
        routing_key=get_routing_key() or "",
        summary=f"💰 Snowflake warehouse {warehouse} over budget ({pct:.0f}%)",
        severity="warning",
        component=f"snowflake.{warehouse}",
        custom_details={
            "warehouse": warehouse,
            "credits_used": credits_used,
            "budget": budget,
            "pct": round(pct, 1),
        },
        dedup_key=f"budget_exceeded_{warehouse}",
    )


def alert_auto_rollback(reason: str, target_tag: str) -> str | None:
    """Trigger PagerDuty pour un auto-rollback PROD."""
    return trigger_incident(
        routing_key=get_routing_key() or "",
        summary=f"🔄 PROD auto-rollback to {target_tag}",
        severity="error",
        component="airflow.prod",
        custom_details={
            "rollback_target": target_tag,
            "reason": reason,
        },
    )


# =============================================================================
# CLI for use in GitHub Actions / scripts
# =============================================================================
if __name__ == "__main__":
    import argparse
    import json

    parser = argparse.ArgumentParser()
    parser.add_argument("--summary", required=True)
    parser.add_argument("--severity", default="error",
                        choices=["critical", "error", "warning", "info"])
    parser.add_argument("--component")
    parser.add_argument("--details", help="JSON string avec custom_details")
    parser.add_argument("--dedup-key")

    args = parser.parse_args()

    details = json.loads(args.details) if args.details else {}

    routing_key = get_routing_key()
    if not routing_key:
        print("⚠️ PAGERDUTY_ROUTING_KEY not set, skipping")
        raise SystemExit(0)  # non-fatal

    result = trigger_incident(
        routing_key=routing_key,
        summary=args.summary,
        severity=args.severity,
        component=args.component,
        custom_details=details,
        dedup_key=args.dedup_key,
    )

    raise SystemExit(0 if result else 1)
