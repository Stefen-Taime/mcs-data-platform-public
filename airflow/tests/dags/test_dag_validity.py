"""
=============================================================================
Test : DAG validity
=============================================================================
Vérifie que tous les DAGs parsent sans erreur et respectent les standards.

Ce test tourne dans la CI avant tout deploy. Si un DAG est cassé, le deploy
est bloqué.

Run avec :
    pytest tests/dags/test_dag_validity.py
=============================================================================
"""

import os
import pathlib

import pytest
from airflow.models import DagBag


@pytest.fixture(scope="session")
def dag_bag() -> DagBag:
    """Charge tous les DAGs du dossier `dags/`."""
    dags_dir = pathlib.Path(__file__).resolve().parents[2] / "dags"
    return DagBag(dag_folder=str(dags_dir), include_examples=False)


def test_no_import_errors(dag_bag: DagBag) -> None:
    """Aucun DAG ne doit avoir d'erreur d'import."""
    assert (
        not dag_bag.import_errors
    ), f"DAG import errors: {dag_bag.import_errors}"


def test_at_least_one_dag(dag_bag: DagBag) -> None:
    """Sanity check : au moins 1 DAG doit être présent."""
    assert len(dag_bag.dags) > 0, "Aucun DAG trouvé dans dags/"


def test_all_dags_have_description(dag_bag: DagBag) -> None:
    """Tous les DAGs doivent avoir une description."""
    missing = [
        dag_id for dag_id, dag in dag_bag.dags.items() if not dag.description
    ]
    assert not missing, f"DAGs sans description : {missing}"


def test_all_dags_have_tags(dag_bag: DagBag) -> None:
    """Tous les DAGs doivent avoir des tags pour faciliter le filtrage."""
    missing = [dag_id for dag_id, dag in dag_bag.dags.items() if not dag.tags]
    assert not missing, f"DAGs sans tags : {missing}"


def test_all_dags_have_owner(dag_bag: DagBag) -> None:
    """Tous les DAGs doivent avoir un owner défini (default_args)."""
    for dag_id, dag in dag_bag.dags.items():
        owner = dag.default_args.get("owner") if dag.default_args else None
        assert (
            owner and owner != "airflow"
        ), f"DAG {dag_id} doit avoir un owner explicite (pas 'airflow')"


def test_all_dags_have_retries(dag_bag: DagBag) -> None:
    """Tous les DAGs doivent configurer des retries (>=1)."""
    for dag_id, dag in dag_bag.dags.items():
        retries = (
            dag.default_args.get("retries", 0) if dag.default_args else 0
        )
        assert (
            retries >= 1
        ), f"DAG {dag_id} doit avoir au moins 1 retry"


def test_no_catchup_in_prod(dag_bag: DagBag) -> None:
    """catchup=False par défaut sauf raison explicite (évite les surprises)."""
    for dag_id, dag in dag_bag.dags.items():
        # Permettre catchup=True si tag explicite "backfill"
        if "backfill" not in (dag.tags or []):
            assert (
                dag.catchup is False
            ), f"DAG {dag_id} doit avoir catchup=False (sauf tag 'backfill')"
