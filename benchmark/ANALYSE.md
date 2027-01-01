# Analyse de l'hybridation doremifasol / MCP Insee

## État initial

La branche `mcp` est à `8c2f17f`. Elle contient `chat_doremifasol()`, le client
`mcpdiffusion_client()`, les outils locaux et l'adaptation des outils MCP à
`ellmer`. Le client MCP utilise JSON-RPC sur HTTP streamable et peut être
réutilisé ; il n'a pas été réimplémenté.

Le serveur public McpDiffusion a été inspecté au commit
`0e70456fa9df8eca0463787ae4664a918a406a96` et sa découverte live a été vérifiée.
Il expose notamment `search_melodi_datasets`, `search_melodi_modalities`,
`get_melodi_observations`, `search_rmes_graphs` et `describe_rmes_resource`.
Les outils SPARQL et de feedback sont exclus par l'adaptateur R existant.

Le catalogue local `ld_complet()` contient alors 1 832 entrées, dont 38 groupes
d'identifiants répétés et 172 entrées sans `date_ref`. Les 423 liens Melodi du
cache respectent `https://api.insee.fr/melodi/file/{dataset_id}/{file_id}`.
Le cas `DS_PRENOM` est bien documenté : le jeu est indisponible au téléchargement,
tandis que `DS_PRENOM_2025_CSV_FR` est disponible et pointe vers le même
`dataset_id` Melodi.

## Choix d'implémentation

- Le catalogue local reste la source de vérité pour les identifiants et la
  téléchargeabilité.
- La recherche locale est déterministe, normalise les accents et la ponctuation,
  pondère les champs et regroupe les millésimes avant le classement.
- La résolution MCP utilise d'abord l'identifiant exact, puis le segment
  `dataset_id` des URL Melodi officielles. Aucune équivalence par similarité de
  nom ou suffixe n'est inventée.
- `rechercherDonnees()` expose les modes `local`, `mcp` et `hybride` sans LLM.
  Le mode local ne fait aucun appel réseau MCP.
- La fusion hybride utilise Reciprocal Rank Fusion (`k = 60`) sur les rangs,
  jamais une addition des scores Elasticsearch et locaux.
- Les références non résolues restent visibles avec un diagnostic. En cas
  d'indisponibilité MCP en mode hybride, un repli local est explicite.
- L'assistant conserve les outils locaux et MCP. Un outil hybride séparé est
  ajouté ; la recherche hybride n'est pas imposée à chaque interaction.
- Le code R proposé est validé avec les métadonnées locales, sérialisé avec
  `deparse()` et jamais exécuté. Les identifiants hostiles et les dates
  ambiguës sont refusés. Les API REST exigent des paramètres explicites.

## Limites connues

- Le catalogue contient `date_ref = 1900-01-01` pour certains fichiers Melodi.
  Cette sentinelle est marquée `date_ref_suspecte` et ne produit pas de code de
  téléchargement tant que sa sémantique n'est pas clarifiée.
- Le MCP documente des jeux et non nécessairement les fichiers locaux. Le nombre
  de lignes peut donc dépasser `n`, car tous les fichiers d'un dataset résolu
  sont conservés pour ne pas perdre les relations un-à-plusieurs.
- Les résultats MCP dépendent d'un snapshot distant potentiellement statique.
- Les tests réseau et les téléchargements restent facultatifs et pilotés par
  `DOREMI_INTEGRATION=true`.

## Benchmark final

Le run du 1er janvier 2027 couvre 28 requêtes, dont 26 avec références attendues.
Il produit 84 lignes avec au maximum cinq résultats par requête, sans repli MCP
ni erreur. Les moyennes sont : original précision@5 `0,215` et rappel `0,571` ;
local `0,154` et `0,417` ; hybride `0,162` et `0,423`. L'hybridation améliore
légèrement la précision@5 mais pas le rappel global dans ce corpus. Les détails
sont dans `resultats.csv` et la methodology dans `README.md`.
