terraform {
  required_version = ">= 1.5.0"

  required_providers {
    astro = {
      source  = "astronomer/astro"
      version = "~> 1.0"
    }
  }

  # Backend S3 (réutilise le bucket créé en Phase 0-bootstrap)
  backend "s3" {
    bucket         = "mcs-data-platform-tf-state-us-east-1"
    key            = "infrastructure/03-astro/terraform.tfstate"
    region         = "us-east-1"
    encrypt        = true
    dynamodb_table = "mcs-data-platform-tf-lock"
  }
}

# -----------------------------------------------------------------------------
# Provider Astro
# -----------------------------------------------------------------------------
# Authentication via env var ASTRO_API_TOKEN (Organization-level API token).
# Obtenu via : Astro UI → Organization Settings → API Tokens → Create
# Permissions requises : Organization Owner (pour créer workspaces + deployments)
# -----------------------------------------------------------------------------
provider "astro" {
  organization_id = var.astro_organization_id
  # token vient de ASTRO_API_TOKEN env var (best practice)
}
