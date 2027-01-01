# Rechercher des données Insee sans modèle de langage

Recherche dans le catalogue local de doremifasol, dans le catalogue
distant McpDiffusion ou dans les deux sources. Le mode `local` n’envoie
jamais la question à un service de recherche externe. Les références MCP
sont rapprochées du catalogue local sans inventer d’identifiants ni
d’information de disponibilité.

## Usage

``` r
rechercherDonnees(
  question,
  n = 10L,
  moteur = c("local", "hybride", "mcp"),
  mcp_url = "https://mcpdiffusion.lab.sspcloud.fr/mcp",
  ...
)
```

## Arguments

- question:

  Description du jeu de données en français ou identifiant exact.

- n:

  Nombre maximal de jeux de données demandés à chaque moteur, entre 1 et
  20.

- moteur:

  `"local"`, `"hybride"` ou `"mcp"`. Les résultats du mode `hybride`
  sont combinés par fusion de rangs réciproques (RRF), sans comparer les
  scores bruts.

- mcp_url:

  URL HTTPS du serveur MCP McpDiffusion.

- ...:

  Arguments internes de test : `entries` pour un catalogue simulé et
  `client` pour un client MCP simulé.

## Value

Un `data.frame` avec les identifiants, libellés, millésimes de
référence, la disponibilité, la provenance, les scores et rangs des
moteurs, les liens, les diagnostics et le code R proposé. Les références
MCP non résolues sont conservées.

## Details

La fusion de rangs réciproques utilise `1 / (60 + rang)` pour chaque
moteur. Les scores bruts ne sont pas additionnés. Si MCP est
indisponible en mode `hybride`, un repli local est explicitement
signalé. `date_ref` est un millésime de référence du catalogue, et non
une période d’observation. Le code R proposé n’est jamais exécuté.

## Examples

``` r
if (FALSE) { # \dontrun{
rechercherDonnees("prénoms des nouveau-nés", moteur = "local")
rechercherDonnees("RP_LOGEMENT", moteur = "local")
rechercherDonnees("logements", moteur = "hybride")
} # }
```
