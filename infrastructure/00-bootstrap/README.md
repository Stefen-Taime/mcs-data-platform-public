# 00-bootstrap

**À exécuter UNE SEULE FOIS, en tout début de projet.**

## Quoi ?

Ce module crée l'infrastructure nécessaire pour que les autres modules Terraform
puissent stocker leur state de manière sécurisée :

- Un bucket S3 `mcs-data-platform-tf-state-us-east-1` (versioning + encryption + private)
- Une table DynamoDB `mcs-data-platform-tf-lock` (pour empêcher les applies concurrents)

## Pourquoi un module séparé ?

C'est un problème de poule-et-œuf :

> Pour utiliser un backend S3, il faut que le bucket existe.
> Mais pour créer le bucket avec Terraform, il faut un backend.

La solution standard : ce module utilise un **state local** (`terraform.tfstate` dans
le dossier). Ce fichier ne doit pas être commité dans Git : même sans credentials,
un state Terraform peut exposer des IDs de compte, ARNs, noms de buckets et parfois
des attributs sensibles selon les providers. Les autres modules utilisent ensuite
le backend S3 créé ici.

## Comment ?

```bash
cd infrastructure/00-bootstrap
terraform init
terraform plan
terraform apply

# Récupère les outputs pour les utiliser dans 01-aws et 02-snowflake
terraform output
```

## Après l'apply

1. Le fichier `terraform.tfstate` est créé localement.
2. **Important** : garde ce fichier localement ou dans un stockage privé chiffré,
   mais ne le publie pas dans le repo.
3. Tous les autres modules pourront maintenant utiliser le bloc :

```hcl
backend "s3" {
  bucket         = "mcs-data-platform-tf-state-us-east-1"
  key            = "<module-name>/terraform.tfstate"
  region         = "us-east-1"
  dynamodb_table = "mcs-data-platform-tf-lock"
  encrypt        = true
}
```

## Si tu veux détruire le bootstrap

⚠️ Le bucket a `prevent_destroy = true`. Pour le supprimer :

1. Édite `main.tf` : retire `lifecycle { prevent_destroy = true }`
2. Vide le bucket manuellement (vu qu'il a versioning, faut purger les versions)
3. Supprime tous les states stockés dans le bucket (sinon tu perds les autres infras)
4. `terraform destroy`

Cette opération est **destructive** et tu perds le state de tous les autres modules.
À ne faire que si tu détruis tout le projet.
