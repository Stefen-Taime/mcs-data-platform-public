# ADR 003 — Stratégie RBAC (Role-Based Access Control)

**Statut** : Accepté
**Date** : 2026-05-01

## Contexte

Snowflake a connu des breaches majeurs en 2024 (165 organisations, millions
d'utilisateurs touchés) dûs principalement à des compromissions de mots de
passe et un RBAC mal configuré. Notre stratégie doit prévenir ce vecteur.

## Décision

### Hiérarchie de rôles

On adopte le pattern **functional roles + access roles** recommandé par Snowflake :

```
ACCOUNTADMIN (built-in, used only for emergencies)
    │
SECURITYADMIN (built-in)
    │
SYSADMIN (built-in, parent de tous les MCS roles)
    ├── MCS_PROD_DEPLOY        (functional, prod CI/CD)
    │       └── MCS_PROD_RW    (access role, R/W sur PROD_DWH)
    ├── MCS_QA_DEPLOY          (functional, QA CI/CD)
    │       └── MCS_QA_RW      (access role, R/W sur QA_DWH)
    ├── MCS_DEV_ENGINEER       (functional, devs en local)
    │       ├── MCS_DEV_RW     (access role, R/W sur DEV_DWH)
    │       └── MCS_PROD_RO    (access role, READ ONLY sur PROD_DWH pour debug)
    ├── MCS_BI_READER          (functional, BI tools)
    │       └── MCS_PROD_RO    (access role, READ ONLY sur PROD_DWH)
    └── MCS_DBT_TRANSFORMER    (functional, dbt service user)
            └── MCS_DEV_RW (dev), MCS_QA_RW (qa), MCS_PROD_RW (prod)
```

### Principes appliqués

1. **Pas d'utilisation directe d'ACCOUNTADMIN** — sauf bootstrap initial et
   urgences. Aucun service user, aucun automation ne tourne avec.

2. **Authentification key-pair RSA seulement pour les service users** —
   pas de password. Mandatory en 2026.

3. **MFA obligatoire pour tous les human users** — Snowflake l'enforce de toute
   façon en 2026.

4. **Functional roles ≠ Access roles** :
   - **Functional roles** = rôles métiers (ce que la personne FAIT) :
     `MCS_BI_READER`, `MCS_DEV_ENGINEER`, `MCS_DBT_TRANSFORMER`
   - **Access roles** = rôles techniques (sur QUOI on agit) :
     `MCS_PROD_RW`, `MCS_PROD_RO`, `MCS_DEV_RW`
   - Les functional roles **inheritent** des access roles
   - On grant les **functional roles aux users**, jamais les access roles directement

5. **Least privilege** : chaque rôle a seulement les permissions strictement
   nécessaires à son job.

6. **Future grants partout** : `GRANT SELECT ON FUTURE TABLES IN SCHEMA ...
   TO ROLE ...` — sinon dbt crée des tables que les BI users ne peuvent pas lire.

7. **Network policies** : restrict l'accès du `MCS_TERRAFORM_SVC` aux IPs des
   GitHub Actions runners + ton IP perso.

8. **Key rotation** : les clés RSA des service users rotent tous les 90 jours.
   Snowflake supporte `RSA_PUBLIC_KEY` + `RSA_PUBLIC_KEY_2` justement pour ça.

### Hiérarchie d'ownership Terraform

Pour éviter les conflits entre repos qui gèrent les mêmes objets :

| Objet | Owner | Repo |
|---|---|---|
| Databases, schemas | Terraform | mcs-data-platform |
| Warehouses, resource monitors | Terraform | mcs-data-platform |
| Roles, users, grants (account-level) | Terraform | mcs-data-platform |
| Tables, views, MV (data objects) | dbt | mcs-data-platform-dbt |
| External volumes, storage integrations | Terraform | mcs-data-platform |

dbt obtient son accès via `MCS_DBT_TRANSFORMER` provisionné par Terraform.

## Implications

- Le service user `MCS_TERRAFORM_SVC` a besoin de `SECURITYADMIN` + `SYSADMIN`
  + `USERADMIN` parce qu'il manage tout (roles, grants, users, infra).
- Les service users `MCS_DBT_SVC` et `MCS_AIRFLOW_SVC` ont seulement leur
  rôle métier.
- Les human users (toi) ont des rôles minimum : `MCS_DEV_ENGINEER` par défaut,
  switch vers `ACCOUNTADMIN` seulement en cas d'urgence avec audit.

## Sources

- Snowflake docs RBAC : https://docs.snowflake.com/en/user-guide/security-access-control
- Snowflake breach 2024 retrospective
- Snowstack 2026 best practices guide
- terraforming-snowflake official tutorial
