# Create an AI chat for Insee datasets

Create or extend an
[ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html) with
tools for searching the local catalogue, listing vintages, and, when
explicitly enabled, downloading data. McpDiffusion tools can also be
added for observations and metadata.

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

  an existing
  [ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html), or
  `NULL` to create one with the OpenAI-compatible SSP Cloud API. Set
  `LLM_API_KEY` to your token and `LLM_API_MODEL` to the model name. The
  endpoint defaults to `https://llm.lab.sspcloud.fr/api` and can be
  overridden with `LLM_API_URL`.

- mcp:

  logical: add Insee McpDiffusion tools?

- mcp_config:

  path to an
  [`mcptools::mcp_tools()`](https://posit-dev.github.io/mcptools/reference/client.html)
  configuration file. If `NULL`, the default Insee McpDiffusion server
  is used.

- allow_download:

  logical: allow the model to download data? Defaults to `FALSE` to
  avoid downloads without explicit user approval.

- ...:

  arguments passed to
  [`ellmer::chat_openai_compatible()`](https://ellmer.tidyverse.org/reference/chat_openai_compatible.html)
  when creating a chat (for example `model`, `base_url`, or
  `credentials`).

## Value

The [ellmer::Chat](https://ellmer.tidyverse.org/reference/Chat.html),
modified in place.

## Details

The local catalogue remains the source of truth for downloads. MCP
results are never copied automatically into that catalogue.

## Examples

``` r
if (FALSE) { # \dontrun{
chat <- chat_doremifasol()
chat$chat("Which datasets contain first names?")
chat_local <- chat_doremifasol(mcp = FALSE)
chat_with_download <- chat_doremifasol(allow_download = TRUE)
} # }
```
