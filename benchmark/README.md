# Benchmark de recherche hybride

## Corpus et méthode

`tests/testthat/fixtures/corpus-recherche.csv` contient 28 requêtes français(es)
couverant les revenus et la pauvreté, les équipements, les prénoms, les logements,
les mobilités, l'emploi, les entreprises, les ménages, les identifiants exacts et
les demandes sans donnée attendue. Chaque ligne documente les identifiants locaux
attendus et leur nature (téléchargeable, documentaire ou indisponible).

Les métriques sont calculées à `n = 5` :

- précision@5 = identifiants pertinents et uniques dans les cinq premiers / nombre
  d'identifiants uniques retenus (ou 0 si aucun résultat) ;
- rappel@5 = identifiants pertinents et uniques / nombre d'identifiants attendus ;
- reciprocal rank du premier résultat pertinent (`0` si aucun) et son rang, `NA` si aucun ;
- moyenne de reciprocal rank (MRR) dans la synthèse, plutôt qu'une moyenne des rangs ;
- part des résultats marqués téléchargeables dans le catalogue local ;
- part des identifiants MCP non résolus ;
- temps écoulé en secondes, avec indication des replis locaux MCP.

Le moteur `original` reproduit la recherche de la branche `mcp` avant modification.
Le moteur `local` utilise le nouveau moteur déterministe. Le moteur `hybride`
utilise `search_melodi_datasets` via `mcpdiffusion_client()` et RRF avec `k = 60`.
Les scores bruts des deux moteurs ne sont pas comparés directement.

Résultat du run du 1er janvier 2027 sur 28 requêtes (26 avec références attendues) :

| Moteur | Précision@5 | Rappel@5 | Temps moyen (s) |
|---|---:|---:|---:|
| Original | 0,215 | 0,571 | 1,48 |
| Local | 0,154 | 0,417 | 3,17 |
| Hybride | 0,162 | 0,423 | 3,95 |

Le run contient 84 lignes, avec au maximum cinq résultats par requête, aucun repli
local MCP et aucune erreur. L'hybridation améliore légèrement la précision@5 dans
ce corpus, mais pas le rappel global ; elle ne doit donc pas être présentée comme
une amélioration systématique. Le taux moyen de références MCP non résolues est
d'environ 1,4 % dans le résultat hybride.

## Exécution

Depuis la racine du package :

```sh
Rscript benchmark/run-benchmark.R
```

Le script charge le catalogue avec `ld_complet()`, initialise le client MCP une
fois et calcule chaque requête une seule fois via `benchmark_recherche()`. Les
résultats sont dédupliqués par identifiant avant le calcul `@5`, et la génération
du code de téléchargement est désactivée pendant le benchmarking. Le mode hybride
peut basculer vers le local en cas d'indisponibilité MCP ; les erreurs par moteur sont
enregistrées dans `erreur` sans interrompre les autres moteurs. La colonne `repli_local`
permet de l'identifier. Les résultats ne doivent pas être présentés comme une
comparaison MCP si ce repli est actif.

## Limites

Le catalogue Melodi distant et les réponses MCP peuvent évoluer. Les mesures sont
donc datées et dépendantes du snapshot utilisé. Les requêtes sans attendus
 (`Q25`, `Q26`) servent à vérifier l'absence de références inventées, mais ne
contribuent pas au rappel. Aucun téléchargement de données et aucune clé LLM ne
sont nécessaires pour ce benchmark.
