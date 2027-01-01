# Proposition de description de pull request

## Résumé

Améliore la fiabilité de la recherche de données Insee en séparant clairement les
opérations déterministes du LLM :

- moteur local normalisé, pondéré et regroupé par identifiant ;
- résolution documentée des identifiants MCP vers les fichiers Melodi locaux ;
- API publique `rechercherDonnees()` avec modes `local`, `mcp` et `hybride` ;
- fusion des rangs par Reciprocal Rank Fusion et repli local explicite ;
- outil `ellmer` hybride en complément des outils existants ;
- génération de code R validée, sans exécution et avec protection contre
  l'injection ;
- corpus de 28 requêtes et benchmark reproductible.

## Points d'attention

- `date_ref = 1900-01-01` est traité comme une sentinelle suspecte et ne donne pas
  lieu à un appel de téléchargement tant que la métadonnée n'est pas clarifiée.
- Le nombre de résultats hybrides peut dépasser `n`, car tous les fichiers d'un
  dataset MCP résolu sont conservés.
- Les mesures MCP dépendent du snapshot distant ;
- les tests réseau restent conditionnés à `DOREMI_INTEGRATION=true`.

## Validation

Les tests unitaires hors réseau et la documentation sont exécutés localement.
Les résultats du benchmark et les limites réseau sont documentés dans
`benchmark/`.
