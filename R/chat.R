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

# Catalogue search and download helpers --------------------------------------

#' @noRd
recherche_catalogue <- function(recherche = "", nombre = 10L) {
  if (!is.character(recherche) || length(recherche) != 1L || is.na(recherche)) {
    stop("Search must be a single character string.", call. = FALSE)
  }
  if (!is.numeric(nombre) || length(nombre) != 1L || is.na(nombre) ||
      nombre < 1 || nombre > 20 || nombre != as.integer(nombre)) {
    stop("The number of results must be an integer between 1 and 20.",
         call. = FALSE)
  }

  ld_c <- ld_complet()
  if (!length(ld_c)) return(jsonlite::toJSON(list(), auto_unbox = TRUE))

  catalogue <- listToDf(
    ld_c,
    vars = c("nom", "libelle", "collection", "date_ref", "disponible", "melodi")
  )

  if (nzchar(trimws(recherche))) {
    texte_catalogue <- vapply(ld_c, function(x) {
      paste(
        c(
          x$nom, x$libelle, x$collection,
          unlist(x$label_col, recursive = TRUE, use.names = FALSE),
          unlist(x$long_col, recursive = TRUE, use.names = FALSE),
          unlist(x$val_col, recursive = TRUE, use.names = FALSE)
        ),
        collapse = " "
      )
    }, character(1))
    texte_catalogue <- normaliser_texte(texte_catalogue)
    termes <- setdiff(
      strsplit(normaliser_texte(recherche), " +")[[1]],
      c(
        "a", "au", "aux", "de", "des", "du", "en", "et", "la", "le",
        "les", "par", "pour", "sur", "un", "une"
      )
    )
    termes <- termes[nzchar(termes)]

    if (length(termes)) {
      score <- vapply(strsplit(texte_catalogue, " +"), function(mots) {
        as.integer(sum(unique(termes) %in% mots))
      }, integer(1))
      conserver <- which(score > 0)
      if (length(conserver)) {
        ordre <- order(-score[conserver], catalogue$nom[conserver])
        catalogue <- catalogue[conserver[ordre], , drop = FALSE]
      } else {
        catalogue <- catalogue[integer(), , drop = FALSE]
      }
    } else {
      catalogue <- catalogue[integer(), , drop = FALSE]
    }
  }

  if (nrow(catalogue) > 0L) {
    catalogue <- catalogue[
      seq_len(min(as.integer(nombre), nrow(catalogue))), , drop = FALSE
    ]
  }
  catalogue$date_ref <- as.character(catalogue$date_ref)
  lignes <- lapply(seq_len(nrow(catalogue)), function(i) {
    as.list(catalogue[i, , drop = FALSE])
  })
  jsonlite::toJSON(lignes, auto_unbox = TRUE, null = "null", na = "null")
}

#' @noRd
normaliser_texte <- function(x) {
  x <- tolower(enc2utf8(x))
  x <- iconv(x, from = "UTF-8", to = "ASCII//TRANSLIT")
  x[is.na(x)] <- ""
  x <- gsub("['\u2019]", " ", x)
  trimws(gsub("[^a-z0-9]+", " ", x))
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
