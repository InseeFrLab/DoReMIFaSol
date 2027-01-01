#' Create an AI chat for Insee datasets
#'
#' Create or extend an [ellmer::Chat] with tools for searching the local
#' catalogue, listing vintages, and, when explicitly enabled, downloading data.
#' McpDiffusion tools can also be added for observations and metadata.
#'
#' The local catalogue remains the source of truth for downloads. MCP results
#' are never copied automatically into that catalogue.
#'
#' @param chat an existing [ellmer::Chat], or `NULL` to create one with the
#'   OpenAI-compatible SSP Cloud API. Set `LLM_API_KEY` to your token and
#'   `LLM_API_MODEL` to the model name. The endpoint defaults to
#'   `https://llm.lab.sspcloud.fr/api` and can be overridden with `LLM_API_URL`.
#' @param mcp logical: add Insee McpDiffusion tools?
#' @param mcp_config path to an [mcptools::mcp_tools()] configuration file. If
#'   `NULL`, the default Insee McpDiffusion server is used.
#' @param allow_download logical: allow the model to download data? Defaults to
#'   `FALSE` to avoid downloads without explicit user approval.
#' @param ... arguments passed to [ellmer::chat_openai_compatible()] when
#'   creating a chat (for example `model`, `base_url`, or `credentials`).
#'
#' @return The [ellmer::Chat], modified in place.
#' @export
#'
#' @examples \dontrun{
#' chat <- chat_doremifasol()
#' chat$chat("Which datasets contain first names?")
#' chat_local <- chat_doremifasol(mcp = FALSE)
#' chat_with_download <- chat_doremifasol(allow_download = TRUE)
#' }
chat_doremifasol <- function(chat = NULL,
                             mcp = TRUE,
                             mcp_config = NULL,
                             allow_download = FALSE,
                             ...) {
  if (!requireNamespace("ellmer", quietly = TRUE)) {
    stop("The 'ellmer' package is required for chat_doremifasol().",
         call. = FALSE)
  }
  if (!is.logical(mcp) || length(mcp) != 1L || is.na(mcp)) {
    stop("`mcp` must be TRUE or FALSE.", call. = FALSE)
  }
  if (!is.logical(allow_download) || length(allow_download) != 1L ||
      is.na(allow_download)) {
    stop("`allow_download` must be TRUE or FALSE.", call. = FALSE)
  }

  if (is.null(chat)) {
    api_url <- Sys.getenv(
      "LLM_API_URL",
      unset = "https://llm.lab.sspcloud.fr/api"
    )
    api_key <- Sys.getenv("LLM_API_KEY", unset = "")
    api_model <- Sys.getenv("LLM_API_MODEL", unset = "")
    if (!nzchar(api_key)) {
      stop("Set the LLM_API_KEY environment variable to your SSP Cloud API token.",
           call. = FALSE)
    }
    if (!nzchar(api_model)) {
      stop("Set the LLM_API_MODEL environment variable to an SSP Cloud model name.",
           call. = FALSE)
    }
    arguments <- list(
      base_url = api_url,
      credentials = function() api_key,
      model = api_model
    )
    chat <- do.call(
      ellmer::chat_openai_compatible,
      utils::modifyList(arguments, list(...))
    )
  } else {
    if (length(list(...)) > 0L) {
      stop("Additional arguments can only be used when creating a chat.",
           call. = FALSE)
    }
    if (!inherits(chat, "Chat")) {
      stop("`chat` must be an 'ellmer::Chat' or NULL.", call. = FALSE)
    }
  }

  prompt <- c(
    chat$get_system_prompt(),
    "You help users find and use Insee datasets with doremifasol.",
    paste(
      "Use the local catalogue tools to verify dataset identifiers and vintages."
    ),
    "Never invent a dataset identifier: use a tool result.",
    "Use the recherche hybride tool for combined local and McpDiffusion catalogue searches;",
    "keep local search for offline/local-only questions and MCP tools for modalities,",
    "observations and RMES metadata. Do not treat MCP identifiers as downloadable without",
    "local resolution and availability validation.",
    paste(
      "Only propose a download when the user explicitly requests it and the",
      "download tool is available."
    ),
    paste(
      "McpDiffusion results can be incomplete or stale; verify identifiers",
      "against the local catalogue before downloading."
    )
  )
  chat$set_system_prompt(paste(prompt, collapse = "\n"))

  destination <- parent.frame()
  chat$register_tools(tools_catalogue(
    allow_download = allow_download,
    envir = destination
  ))
  if (mcp) {
    chat$register_tools(tools_mcpdiffusion(config = mcp_config))
    chat$register_tools(tools_recherche_hybride())
  }

  chat
}

# Local catalogue tools -------------------------------------------------------

#' @noRd
tools_catalogue <- function(allow_download = FALSE, envir = parent.frame()) {
  outils <- list(
    ellmer::tool(
      function(recherche = "", nombre = 10L) {
        recherche_catalogue(recherche, nombre = nombre)
      },
      name = "rechercher_donnees",
      description = paste(
        "Search the local doremifasol catalogue using a French description.",
        "Returns identifiers, labels, collections, vintages, and availability.",
        "Use this before proposing an identifier or a download."
      ),
      arguments = list(
        recherche = ellmer::type_string(
          paste(
            "French description of the datasets to find; an empty string lists all."
          ),
          required = FALSE
        ),
        nombre = ellmer::type_integer(
          "Maximum number of results, between 1 and 20.",
          required = FALSE
        )
      )
    ),
    ellmer::tool(
      function(donnees) {
        millesimesAnnexes(donnees)
      },
      name = "millesimes_donnees",
      description = "List vintages for an exact identifier in the local catalogue.",
      arguments = list(
        donnees = ellmer::type_string(
          "Exact catalogue identifier, for example DS_PRENOM."
        )
      )
    )
  )

  if (isTRUE(allow_download)) {
    outils <- c(outils, list(ellmer::tool(
      function(donnees, date = NULL, variables = NULL) {
        telechargerAnnexe(donnees, date, variables, envir = envir)
      },
      name = "telecharger_donnees",
      description = paste(
        "Download and load data into R from an identifier validated by the local catalogue.",
        "Do not use an identifier supplied only by McpDiffusion without local verification."
      ),
      arguments = list(
        donnees = ellmer::type_string("Exact identifier in the local catalogue."),
        date = ellmer::type_string(
          paste(
            "Vintage YYYY, a date, or 'dernier'. Leave empty if no date is required."
          ),
          required = FALSE
        ),
        variables = ellmer::type_array(
          ellmer::type_string(),
          "Variables to import, if requested by the user.",
          required = FALSE
        )
      )
    )))
  }

  outils
}

# Outils de téléchargement du catalogue et de recherche combinée -------------

#' @noRd
tools_recherche_hybride <- function() {
  if (!requireNamespace("ellmer", quietly = TRUE)) {
    stop("Le package 'ellmer' est requis pour la recherche hybride.", call. = FALSE)
  }
  list(ellmer::tool(
    function(question, nombre = 10L) {
      resultat <- rechercherDonnees(question, n = nombre, moteur = "hybride")
      # The ellmer tool returns readable text; the complete data.frame remains
      # available programmatically through rechercherDonnees().
      if (!nrow(resultat)) return("Aucun resultat de recherche.")
      lignes <- vapply(seq_len(nrow(resultat)), function(i) {
        paste(
          c(
            resultat$nom_court[[i]],
            if (!is.na(resultat$libelle[[i]]) && nzchar(resultat$libelle[[i]])) {
              resultat$libelle[[i]]
            } else NULL,
            if (isTRUE(resultat$disponible_telechargement[[i]])) {
              "[telechargeable]"
            } else {
              "[documentaire/non resolu]"
            },
            if (!is.na(resultat$code_r[[i]])) resultat$code_r[[i]] else NULL,
            if (!is.na(resultat$diagnostic[[i]])) resultat$diagnostic[[i]] else NULL
          ),
          collapse = " | "
        )
      }, character(1))
      paste(c("Resultats de recherche hybride :", lignes), collapse = "\n")
    },
    name = "rechercher_donnees_hybride",
    description = paste(
      "Search the local doremifasol catalogue and the Insee McpDiffusion catalogue,",
      "resolve MCP identifiers to documented local files, and rank the results.",
      "Use for combined catalogue searches. Returns identifiers, availability,",
      "documentation and validated R download code when available; never executes it."
    ),
    arguments = list(
      question = ellmer::type_string("French description or exact dataset identifier."),
      nombre = ellmer::type_integer(
        "Maximum number of results, between 1 and 20.", required = FALSE
      )
    )
  ))
}

#' @noRd
millesimesAnnexes <- function(donnees) {
  if (!is.character(donnees) || length(donnees) != 1L || is.na(donnees) ||
      !nzchar(donnees)) {
    stop("Provide one dataset identifier.", call. = FALSE)
  }
  valeurs <- millesimesDisponibles(toupper(donnees))
  jsonlite::toJSON(
    list(donnees = toupper(donnees), millesimes = valeurs),
    auto_unbox = TRUE,
    null = "null"
  )
}

#' @noRd
telechargerAnnexe <- function(donnees, date = NULL, variables = NULL,
                              envir = parent.frame(),
                              telecharger = telechargerDonnees,
                              valider = infosDonnees) {
  if (!is.character(donnees) || length(donnees) != 1L || is.na(donnees) ||
      !nzchar(donnees)) {
    stop("Provide one dataset identifier.", call. = FALSE)
  }
  if (is.character(date) && length(date) == 1L && !nzchar(date)) date <- NULL
  if (!is.null(date) &&
      (length(date) != 1L || is.na(date) || !is.character(date))) {
    stop("Date must be a single character string or NULL.", call. = FALSE)
  }
  if (!is.null(variables) &&
      (!is.character(variables) && !is.list(variables))) {
    stop("Variables must be a character vector or list.", call. = FALSE)
  }
  if (!is.null(variables)) variables <- as.character(unlist(variables))
  if (anyNA(variables)) stop("Variables cannot contain NA.", call. = FALSE)
  if (!is.environment(envir)) {
    stop("`envir` must be an environment.", call. = FALSE)
  }

  nom_objet <- make.names(paste0("donnees_", tolower(donnees)))
  if (exists(nom_objet, envir = envir, inherits = FALSE)) {
    stop("Object '", nom_objet, "' already exists; it will not be overwritten.",
         call. = FALSE)
  }

  # Validate the local identifier and date before any download.
  valider(donnees, date, silencieux = TRUE)
  resultat <- telecharger(donnees, date = date, vars = variables)
  assign(nom_objet, resultat, envir = envir)

  if (is.data.frame(resultat)) {
    resume <- list(
      nom = toupper(donnees),
      objet = nom_objet,
      lignes = nrow(resultat),
      variables = names(resultat),
      message = "Data loaded into R; values are not returned to the model."
    )
  } else {
    resume <- list(
      nom = toupper(donnees),
      objet = nom_objet,
      tables = names(resultat),
      message = "Data loaded into R; objects are available in the R session."
    )
  }
  jsonlite::toJSON(resume, auto_unbox = TRUE, null = "null")
}
