# Créer un chat d’IA pour les données de l’Insee

Crée ou complète un
[ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html) avec
des outils pour rechercher dans le catalogue local, lister les
millésimes et, lorsqu’il est explicitement autorisé, télécharger des
données. Des outils McpDiffusion peuvent également être ajoutés pour les
observations et les métadonnées.

## Usage

``` r
chat_doremifasol(
  chat = NULL,
  mcp = TRUE,
  mcp_config = NULL,
  allow_download = FALSE,
  ...
)
```

## Arguments

- chat:

  un [ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html)
  existant, ou `NULL` pour en créer un avec l’API compatible OpenAI du
  SSP Cloud. Définis `LLM_API_KEY` avec ton jeton et `LLM_API_MODEL`
  avec le nom du modèle. Le point de terminaison utilise par défaut
  `https://llm.lab.sspcloud.fr/api` et peut être remplacé par
  `LLM_API_URL`.

- mcp:

  logique : ajouter les outils Insee McpDiffusion ?

- mcp_config:

  chemin du fichier de configuration de
  [`mcptools::mcp_tools()`](https://posit-dev.github.io/mcptools/reference/client.html).
  Si `NULL`, le serveur Insee McpDiffusion par défaut est utilisé.

- allow_download:

  logique : autoriser le modèle à télécharger des données ? Par défaut,
  `FALSE` pour éviter les téléchargements sans accord explicite de
  l’utilisateur.

- ...:

  arguments transmis à
  [`ellmer::chat_openai_compatible()`](https://ellmer.tidyverse.org/reference/chat_openai_compatible.html)
  lors de la création du chat, par exemple `model`, `base_url` ou
  `credentials`.

## Value

Le [ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html),
modifié sur place.

## Details

Le catalogue local reste la source de référence pour les
téléchargements. Les résultats MCP ne sont jamais copiés automatiquement
dans ce catalogue.

## Examples

``` r
if (FALSE) { # \dontrun{
chat <- chat_doremifasol()
chat$chat("Quelles données contiennent des prénoms ?")
chat_local <- chat_doremifasol(mcp = FALSE)
chat_with_download <- chat_doremifasol(allow_download = TRUE)
} # }
```
