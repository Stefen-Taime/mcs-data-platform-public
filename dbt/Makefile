# =============================================================================
# Makefile pour mcs-data-platform-dbt
# =============================================================================
# Utilisation : make <target>
# Liste des targets : make help
# =============================================================================

.PHONY: help setup install deps debug compile build run test docs lint fmt clean

DBT_TARGET ?= dev

help:  ## Liste les targets disponibles
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

setup: install deps debug  ## Setup complet : install + deps + debug

install:  ## Installe les dépendances Python (dbt-snowflake, sqlfluff, etc.)
	pip install -r requirements.txt

deps:  ## dbt deps (installe les packages dbt)
	dbt deps

debug:  ## dbt debug (vérifie la connexion)
	dbt debug --target $(DBT_TARGET)

compile:  ## dbt compile (parse + compile sans exécuter)
	dbt compile --target $(DBT_TARGET)

build:  ## dbt build (run + test en une commande, ordre DAG)
	dbt build --target $(DBT_TARGET)

run:  ## dbt run (matérialise les modèles)
	dbt run --target $(DBT_TARGET)

test:  ## dbt test (exécute les data tests)
	dbt test --target $(DBT_TARGET)

source-freshness:  ## Vérifie la freshness des sources
	dbt source freshness --target $(DBT_TARGET)

# -----------------------------------------------------------------------------
# Slim CI : build seulement les modèles modifiés (avec deferral à prod)
# -----------------------------------------------------------------------------
slim-build:  ## Slim CI build (state:modified+ avec deferral à prod)
	dbt build \
		--select state:modified+ \
		--defer \
		--state ./prod-manifest \
		--target $(DBT_TARGET) \
		--fail-fast

# -----------------------------------------------------------------------------
# Documentation
# -----------------------------------------------------------------------------
docs:  ## Génère la doc et la sert sur localhost:8080
	dbt docs generate --target $(DBT_TARGET)
	dbt docs serve --port 8080

docs-generate:  ## Génère la doc sans serve (pour CI)
	dbt docs generate --target $(DBT_TARGET)

# -----------------------------------------------------------------------------
# Linting
# -----------------------------------------------------------------------------
lint:  ## SQLFluff lint (check sans modifier)
	sqlfluff lint models/

fmt:  ## SQLFluff fix (auto-fix)
	sqlfluff fix models/ --force

# -----------------------------------------------------------------------------
# Cleanup
# -----------------------------------------------------------------------------
clean:  ## dbt clean (supprime target/ et dbt_packages/)
	dbt clean

# -----------------------------------------------------------------------------
# Targets selectifs par layer
# -----------------------------------------------------------------------------
build-staging:  ## Build seulement la couche staging
	dbt build --select tag:staging --target $(DBT_TARGET)

build-marts:  ## Build seulement la couche marts (avec amont)
	dbt build --select +tag:marts --target $(DBT_TARGET)

# -----------------------------------------------------------------------------
# Project evaluator : enforce les best practices
# -----------------------------------------------------------------------------
evaluate:  ## Run dbt-project-evaluator (best practices check)
	dbt run --select package:dbt_project_evaluator --target $(DBT_TARGET)
	dbt test --select package:dbt_project_evaluator --target $(DBT_TARGET)
