# ADR 001 — Iceberg vs Native Snowflake tables

**Statut** : Accepté
**Date** : 2026-05-01
**Contexte** : POC mcs-data-platform / Belron Canada Solutions Architect role

## Contexte

mcs-data-platform doit servir de POC démontrant une plateforme de données moderne 2026.
On doit choisir entre stocker les données en :

1. **Tables natives Snowflake** (storage proprietary, géré 100% par Snowflake)
2. **Tables Iceberg managed by Snowflake** (storage S3 client, métadonnées Snowflake)
3. **Tables Iceberg externally managed** (storage S3 + catalogue externe ex. AWS Glue)

## Décision

**Architecture hybride** :

- **Couche RAW (landing)** → Tables Iceberg managed by Snowflake, sur S3 client
- **Couches STG / INT / MRT** → Tables natives Snowflake

## Justification

### Pourquoi Iceberg pour le RAW

1. **Interopérabilité** : si demain on veut ajouter Spark, Trino, ou Athena pour
   lire les mêmes données, c'est gratuit. Pas de duplication.

2. **Cost control** : le storage S3 est ~5x moins cher que le storage Snowflake
   (Snowflake-managed est égal en prix mais on a la flexibilité de migrer).

3. **Append-only friendly** : la couche RAW ne fait que des INSERT (pas de UPDATE).
   Les limitations Iceberg sur les writes fréquents ne s'appliquent pas.

4. **2026 buzzword** : Snowflake a lancé "Snowflake Storage for Iceberg" en GA
   début 2026. Démontrer cette compétence en entrevue est différenciant.

### Pourquoi natives pour STG / INT / MRT

1. **Performance des MERGE** : les couches transformées font beaucoup de UPDATE
   (SCD Type 2, incremental dbt). Iceberg copy-on-write est lent pour ça.

2. **Time travel + Fail-safe** : disponibles seulement sur les natives. Critique
   pour le compliance et la récupération d'erreurs.

3. **Clustering automatique** : optimisations Snowflake natives (search optimization,
   automatic clustering) plus matures que sur Iceberg.

4. **Concurrency BI** : les tables natives gèrent mieux les patterns
   high-concurrency low-latency typiques du BI.

## Alternatives considérées

### Alternative 1 : Iceberg externally managed (AWS Glue Catalog)

Permet à n'importe quel moteur de **read AND write**. Mais :

- Setup ~10x plus complexe (AWS Glue, Lake Formation, IAM)
- Snowflake en read-only seulement (limite la flexibilité du POC)
- Pas pertinent pour un POC qui démontre Snowflake comme stack principal

### Alternative 2 : 100% natives

Plus simple. Mais :

- Pas de différenciation 2026
- Pas de showcase de la flexibilité lakehouse
- Vendor lock-in storage Snowflake

### Alternative 3 : 100% Iceberg

Moderne mais :

- Performance dégradée sur les couches transformées
- Pas de time travel / fail-safe
- Pas pratique pour les POCs avec démos répétées

## Implications

- Le bucket S3 `mcs-poc-iceberg-data-us-east-1` doit être dans la même région
  que le compte Snowflake (us-east-1).
- L'IAM role et l'external volume doivent être configurés (voir 01-aws + 02-snowflake).
- Le pattern 2-step apply Terraform est nécessaire (chicken-and-egg sur l'IAM user ARN).
- Les modèles dbt staging doivent référencer les Iceberg tables RAW via `{{ source() }}`.

## Sources

- Snowflake docs : https://docs.snowflake.com/en/user-guide/tables-iceberg
- Capital One blog (cas d'usage prod) : https://www.capitalone.com/software/blog/iceberg-tables-lakehouse-architecture/
- Snowflake announcement Storage for Iceberg (2026)
