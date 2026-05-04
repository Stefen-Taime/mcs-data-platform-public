# 📋 Description

<!-- Décris brièvement ce que cette PR fait. Ex : "Ajoute fct_subscriptions" -->

## 🎯 Type de changement

- [ ] 🆕 New model (staging / intermediate / mart / snapshot)
- [ ] 🐛 Bug fix (correction d'un modèle existant)
- [ ] ♻️ Refactoring (pas de changement de logique métier)
- [ ] 🧪 Tests (ajout ou modification de tests)
- [ ] 📚 Documentation
- [ ] 🔧 Config / tooling (dbt_project.yml, packages.yml, GitHub Actions...)
- [ ] 💥 Breaking change (impact sur les consumers downstream)

## ✅ Checklist auteur

- [ ] J'ai testé localement avec `make build` sur target `dev`
- [ ] Le code passe `make lint` (SQLFluff)
- [ ] Tous les nouveaux modèles ont une `description` dans leur YAML
- [ ] Les PKs ont des tests `unique` + `not_null` (severity error)
- [ ] Les FKs ont des tests `relationships` (severity warn minimum)
- [ ] J'ai mis à jour la documentation si nécessaire
- [ ] Si c'est un breaking change, j'ai prévenu les owners des `_exposures.yml`

## 📊 Modèles affectés

<!-- La CI va lister automatiquement les modèles modifiés. -->
<!-- Si breaking change, lister ici les downstream consumers à prévenir. -->

## 🧪 Tests métier ajoutés

<!-- Si la PR introduit une logique business non triviale, lister les tests singuliers
     ajoutés dans tests/. Exemple :
     - assert_revenue_matches_payments.sql -->

## 🔗 Lien Jira / ticket

<!-- Ex : https://mcsedition.atlassian.net/browse/DATA-123 -->

## 📸 Screenshots / lineage

<!-- Si pertinent, capture du DAG dbt docs. -->

---

**Reviewer** : ne mergez pas si la CI Slim CI a échoué. Le PR schema sera nettoyé automatiquement à la fermeture.
