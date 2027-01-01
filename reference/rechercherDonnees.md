# Search Insee data without a language model

Search the local doremifasol catalogue, the remote McpDiffusion
catalogue, or both sources. The `local` mode never sends the question to
an external search service. MCP references are resolved against the
local catalogue without inventing identifiers or availability.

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

  French description or exact dataset identifier.

- n:

  Maximum number of datasets requested from each engine, between 1 and
  20.

- moteur:

  `"local"`, `"mcp"` or `"hybride"`. Results from the `hybride` mode are
  combined with Reciprocal Rank Fusion (RRF), without comparing raw
  engine scores.

- mcp_url:

  HTTPS URL of the McpDiffusion MCP server.

- ...:

  Internal test arguments: `entries` for a simulated catalogue and
  `client` for a simulated MCP client.

## Value

A `data.frame` with identifiers, labels, reference vintages,
availability, provenance, engine scores and ranks, links, diagnostics
and proposed R code. Unresolved MCP references are retained.

## Details

RRF uses `1 / (60 + rank)` for each engine. Raw scores are not added. If
MCP is unavailable in `hybride` mode, a local fallback is explicitly
diagnosed. `date_ref` is a catalogue reference vintage, not an
observation period. Proposed R code is never executed.

## Examples

``` r
if (FALSE) { # \dontrun{
rechercherDonnees("prenoms des nouveau-nes", moteur = "local")
rechercherDonnees("RP_LOGEMENT", moteur = "local")
rechercherDonnees("logements", moteur = "hybride")
} # }
```
