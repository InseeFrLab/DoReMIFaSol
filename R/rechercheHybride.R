# Recherche programmatique locale, MCP et hybride ---------------------------

#' Rechercher des données Insee sans modèle de langage
#'
#' Recherche dans le catalogue local de doremifasol, dans le catalogue distant
#' McpDiffusion ou dans les deux sources. Le mode `local` n’envoie jamais la
#' question à un service de recherche externe. Les références MCP sont rapprochées
#' du catalogue local sans inventer d’identifiants ni d’information de disponibilité.
#'
#' @param question Description du jeu de données en français ou identifiant exact.
#' @param n Nombre maximal de jeux de données demandés à chaque moteur, entre 1 et 20.
#' @param moteur `"local"`, `"hybride"` ou `"mcp"`. Les résultats du mode `hybride`
#'   sont combinés par fusion de rangs réciproques (RRF), sans comparer les scores bruts.
#' @param mcp_url URL HTTPS du serveur MCP McpDiffusion.
#' @param code_telechargement logique : générer le code R de téléchargement ?
#'   À `FALSE` pour les recherches qui serviraient uniquement à classer les résultats.
#' @param ... Arguments internes de test : `entries` pour un catalogue simulé et
#'   `client` pour un client MCP simulé.
#'
#' @return Un `data.frame` avec les identifiants, libellés, millésimes de référence,
#'   la disponibilité, la provenance, les scores et rangs des moteurs, les liens,
#'   les diagnostics et le code R proposé. Les références MCP non résolues sont conservées.
#'
#' @details
#' La fusion de rangs réciproques utilise `1 / (60 + rang)` pour chaque moteur.
#' Les scores bruts ne sont pas additionnés. Si MCP est indisponible en mode `hybride`,
#' un repli local est explicitement signalé. Un identifiant exact dans la question est
#' placé en première position après la fusion. `date_ref` est un millésime de référence
#' du catalogue, et non une période d’observation. Le code R proposé n’est jamais exécuté.
#'
#' @export
#'
#' @examples \dontrun{
#' rechercherDonnees("prénoms des nouveau-nés", moteur = "local")
#' rechercherDonnees("RP_LOGEMENT", moteur = "local")
#' rechercherDonnees("logements", moteur = "hybride")
#' }
rechercherDonnees <- function(question,
                              n = 10L,
                              moteur = c("local", "hybride", "mcp"),
                              mcp_url = "https://mcpdiffusion.lab.sspcloud.fr/mcp",
                              code_telechargement = TRUE,
                              ...) {
  moteur <- match.arg(moteur)
  if (!is.character(question) || length(question) != 1L || is.na(question) ||
      !nzchar(trimws(question))) {
    stop("`question` must be a nonempty character string.", call. = FALSE)
  }
  if (!is.numeric(n) || length(n) != 1L || is.na(n) || n < 1 || n > 20 ||
      n != as.integer(n)) {
    stop("`n` must be an integer between 1 and 20.", call. = FALSE)
  }
  arguments <- list(...)
  if (length(code_telechargement) != 1L || is.na(code_telechargement) ||
      !is.logical(code_telechargement)) {
    stop("`code_telechargement` must be TRUE or FALSE.", call. = FALSE)
  }
  if (length(setdiff(names(arguments), c("entries", "client")))) {
    stop("Unknown arguments.", call. = FALSE)
  }
  entries <- arguments$entries
  if (is.null(entries)) entries <- ld_complet()
  client <- arguments$client

  local <- recherche_catalogue_structuree(
    question, nombre = as.integer(n), entries = entries
  )
  attr(local, "entries") <- entries
  local <- formater_resultats_recherche(
    local, moteur = "local", entries = entries,
    code_telechargement = code_telechargement
  )
  if (moteur == "local") return(local)

  if (is.null(client)) client <- mcpdiffusion_client(mcp_url)
  if (is.function(client$connect)) {
    tryCatch(client$connect(), error = function(e) NULL)
  }
  mcp <- tryCatch(
    recherche_mcp_structuree(
      question, n = as.integer(n), client = client, entries = entries
    ),
    error = function(e) {
      structure(list(erreur = conditionMessage(e)), class = "doremifasol_mcp_error")
    }
  )
  if (inherits(mcp, "doremifasol_mcp_error")) {
    if (moteur == "mcp") stop("MCP search failed: ", mcp$erreur, call. = FALSE)
    local$diagnostic <- paste("MCP indisponible; repli local:", mcp$erreur)
    attr(local, "fallback") <- "local"
    return(local)
  }

  attr(mcp, "entries") <- entries
  mcp <- formater_resultats_recherche(
    mcp, moteur = "mcp", entries = entries,
    code_telechargement = code_telechargement
  )
  if (moteur == "mcp") {
    if (nzchar(normaliser_texte(question))) {
      exact <- which(normaliser_texte(mcp$nom_court) == normaliser_texte(question))
      if (length(exact)) {
        mcp <- mcp[c(exact, setdiff(seq_len(nrow(mcp)), exact)), , drop = FALSE]
      }
    }
    return(mcp)
  }
  fusion <- fusionner_rrf(local, mcp, question = question)
  attr(fusion, "entries") <- entries
  formater_resultats_recherche(
    fusion, moteur = "hybride", entries = entries,
    code_telechargement = code_telechargement
  )
}

# Common result schema: one row per local file or unresolved MCP reference.
schema_recherche <- function() {
  data.frame(
    nom_court = character(), libelle = character(), collection = character(),
    millesimes = character(), millesimes_texte = character(),
    disponible_documentaire = logical(), disponible_telechargement = logical(),
    api_rest = logical(), liens = character(), provenance = character(),
    identifiant_mcp = character(), methode_rapprochement = character(),
    justification_rapprochement = character(), score_local = numeric(),
    rang_local = integer(), score_mcp = numeric(), rang_mcp = integer(),
    score_rrf = numeric(), code_r = character(), statut_resolution = character(),
    diagnostic = character(), date_ref_suspecte = logical(),
    stringsAsFactors = FALSE
  )
}

ligne_vide_recherche <- function() {
  x <- schema_recherche()
  x[1, , drop = FALSE]
}

#' @noRd
recherche_mcp_structuree <- function(question, n = 10L, client,
                                     entries = ld_complet()) {
  if (is.null(client) || !is.function(client$request)) {
    stop("A valid MCP client is required.", call. = FALSE)
  }
  reponse <- client$request("tools/call", list(
    name = "search_melodi_datasets",
    arguments = list(query = question, number_of_datasets = as.integer(n))
  ))
  resultat <- mcpdiffusion_parse_result(reponse)
  if (is.null(resultat$results) || !is.list(resultat$results)) {
    stop("Malformed MCP response: missing results.", call. = FALSE)
  }

  records <- list()
  index_catalogue <- index_melodi(entries)
  for (rang in seq_along(resultat$results)) {
    x <- resultat$results[[rang]]
    if (!is.list(x) || is.null(x$dataset_id) || length(x$dataset_id) != 1L ||
        is.na(x$dataset_id) || !nzchar(as.character(x$dataset_id))) {
      stop("Malformed MCP response: invalid dataset_id.", call. = FALSE)
    }
    identifiant <- toupper(as.character(x$dataset_id))
    resolution <- resoudre_reference_mcp(
      identifiant, entries = entries, index = index_catalogue
    )
    description <- x$dataset_description
    if (!is.list(description)) {
      description <- list(content = as.character(description %||% ""))
    }
    score <- suppressWarnings(as.numeric(x$dataset_score %||% NA_real_))
    if (length(score) != 1L || is.na(score) || !is.finite(score)) score <- NA_real_

    if (resolution$statut == "non_resolu" || !nrow(resolution$candidats)) {
      ligne <- ligne_vide_recherche()
      ligne$nom_court <- identifiant
      ligne$libelle <- if (!is.null(description$content) &&
                           length(description$content) == 1L &&
                           !is.na(description$content) &&
                           nzchar(description$content)) {
        as.character(description$content)
      } else {
        identifiant
      }
      ligne$disponible_documentaire <- NA
      ligne$disponible_telechargement <- NA
      ligne$api_rest <- NA
      ligne$statut_resolution <- "non_resolu"
      ligne$diagnostic <- "Identifiant MCP sans correspondance locale documentee."
      ligne$identifiant_mcp <- identifiant
      ligne$score_mcp <- score
      ligne$rang_mcp <- rang
      records <- c(records, list(ligne))
      next
    }

    for (i in seq_len(nrow(resolution$candidats))) {
      candidat <- resolution$candidats[i, , drop = FALSE]
      ligne <- ligne_vide_recherche()
      ligne$nom_court <- candidat$nom
      ligne$libelle <- if (!is.na(candidat$libelle) && nzchar(candidat$libelle)) {
        candidat$libelle
      } else if (!is.null(description$content) &&
                 length(description$content) == 1L &&
                 !is.na(description$content) && nzchar(description$content)) {
        as.character(description$content)
      } else {
        candidat$nom
      }
      ligne$collection <- candidat$collection
      ligne$millesimes <- candidat$millesimes
      ligne$millesimes_texte <- candidat$millesimes_texte
      ligne$disponible_documentaire <- candidat$disponible_documentaire
      ligne$disponible_telechargement <- candidat$disponible_telechargement
      ligne$api_rest <- candidat$api_rest
      ligne$liens <- candidat$liens
      ligne$methode_rapprochement <- candidat$methode_rapprochement
      ligne$justification_rapprochement <- candidat$justification_rapprochement
      ligne$statut_resolution <- "resolu"
      ligne$identifiant_mcp <- identifiant
      ligne$score_mcp <- score
      ligne$rang_mcp <- rang
      ligne$date_ref_suspecte <- candidat$date_ref_suspecte
      records <- c(records, list(ligne))
    }
  }
  if (!length(records)) return(schema_recherche())
  resultat <- do.call(rbind, records)
  rownames(resultat) <- NULL
  resultat
}

mcpdiffusion_parse_result <- function(reponse) {
  # A text content item is also returned by mcpdiffusion_result() as a JSON
  # string. Handle that form before inspecting list fields.
  if (is.character(reponse)) {
    texte <- paste(reponse, collapse = "\n")
    if (!nzchar(texte)) stop("Malformed MCP response: no content.", call. = FALSE)
    resultat <- tryCatch(
      jsonlite::fromJSON(texte, simplifyVector = FALSE),
      error = function(e) {
        stop("Malformed MCP JSON response: ", conditionMessage(e), call. = FALSE)
      }
    )
    if (!is.list(resultat)) stop("Malformed MCP JSON response.", call. = FALSE)
    return(resultat)
  }
  if (!is.list(reponse)) stop("Malformed MCP response.", call. = FALSE)

  if (isTRUE(reponse$isError)) {
    texte <- vapply(reponse$content %||% list(), function(x) {
      if (identical(x$type, "text")) as.character(x$text %||% "") else ""
    }, character(1))
    stop(paste(texte[nzchar(texte)], collapse = "\n"), call. = FALSE)
  }
  if (is.list(reponse$structuredContent)) return(reponse$structuredContent)

  texte <- NULL
  if (is.list(reponse$content)) {
    texte <- vapply(reponse$content, function(x) {
      if (identical(x$type, "text")) as.character(x$text %||% "") else ""
    }, character(1))
    texte <- paste(texte[nzchar(texte)], collapse = "\n")
  }
  if (is.null(texte) || !nzchar(texte)) {
    stop("Malformed MCP response: no content.", call. = FALSE)
  }
  resultat <- tryCatch(
    jsonlite::fromJSON(texte, simplifyVector = FALSE),
    error = function(e) {
      stop("Malformed MCP JSON response: ", conditionMessage(e), call. = FALSE)
    }
  )
  if (!is.list(resultat)) stop("Malformed MCP JSON response.", call. = FALSE)
  resultat
}

fusionner_rrf <- function(local, mcp, k = 60, question = NULL) {
  if (!nrow(local) && !nrow(mcp)) return(schema_recherche())
  # Keep one row per file. The MCP rank is the dataset rank shared by all
  # files resolved from that dataset.
  local$cle <- toupper(local$nom_court)
  mcp$cle <- toupper(mcp$identifiant_mcp)
  for (identifiant in unique(mcp$cle)) {
    candidats <- toupper(mcp$nom_court[mcp$cle == identifiant])
    local$cle[local$cle %in% candidats] <- identifiant
  }

  cles <- unique(c(local$cle, mcp$cle))
  records <- list()
  for (cle in cles) {
    l <- local[local$cle == cle, , drop = FALSE]
    m <- mcp[mcp$cle == cle, , drop = FALSE]
    if (!nrow(l) && !nrow(m)) next
    rang_local <- if (nrow(l)) min(l$rang_local, na.rm = TRUE) else NA_integer_
    rang_mcp <- if (nrow(m)) min(m$rang_mcp, na.rm = TRUE) else NA_integer_
    if (!is.finite(rang_local)) rang_local <- NA_integer_
    if (!is.finite(rang_mcp)) rang_mcp <- NA_integer_

    lignes <- if (nrow(l)) {
      lapply(seq_len(nrow(l)), function(i) {
        ligne <- l[i, , drop = FALSE]
        ligne$rang_local <- l$rang_local[[i]]
        ligne$rang_mcp <- rang_mcp
        ligne$score_rrf <- (if (is.finite(ligne$rang_local)) {
          1 / (k + ligne$rang_local)
        } else 0) +
          (if (is.finite(rang_mcp)) 1 / (k + rang_mcp) else 0)
        ligne$provenance <- if (nrow(m)) "local+mcp" else "local"
        if (nrow(m)) {
          for (colonne in c(
            "identifiant_mcp", "methode_rapprochement", "justification_rapprochement",
            "statut_resolution", "diagnostic", "score_mcp"
          )) {
            ligne[[colonne]] <- m[[colonne]][[1]]
          }
        }
        ligne
      })
    } else list()

    if (nrow(m)) {
      candidats_locaux <- toupper(l$nom_court)
      for (j in seq_len(nrow(m))) {
        if (toupper(m$nom_court[[j]]) %in% candidats_locaux) next
        ligne <- m[j, , drop = FALSE]
        ligne$rang_local <- NA_integer_
        ligne$rang_mcp <- m$rang_mcp[[j]]
        ligne$score_rrf <- if (is.finite(ligne$rang_mcp)) {
          1 / (k + ligne$rang_mcp)
        } else 0
        ligne$provenance <- "mcp"
        lignes <- c(lignes, list(ligne))
      }
    }
    records <- c(records, lignes)
  }
  if (!length(records)) return(schema_recherche())
  resultat <- do.call(rbind, records)
  resultat <- resultat[order(-resultat$score_rrf, resultat$nom_court), , drop = FALSE]
  if (!is.null(question) && nzchar(normaliser_texte(question))) {
    exact <- which(normaliser_texte(resultat$nom_court) == normaliser_texte(question))
    if (length(exact)) {
      resultat <- resultat[c(exact, setdiff(seq_len(nrow(resultat)), exact)), , drop = FALSE]
    }
  }
  rownames(resultat) <- NULL
  resultat
}

formater_resultats_recherche <- function(resultat,
                                         moteur = c("local", "mcp", "hybride"),
                                         entries = NULL,
                                         code_telechargement = TRUE) {
  moteur <- match.arg(moteur)
  if (!nrow(resultat)) return(schema_recherche())
  if (is.null(resultat$nom_court)) resultat$nom_court <- resultat$nom
  if (is.null(resultat$provenance)) resultat$provenance <- moteur
  if (is.null(entries)) entries <- attr(resultat, "entries")
  for (colonne in setdiff(names(schema_recherche()), names(resultat))) {
    resultat[[colonne]] <- NA
  }
  resultat$code_r <- if (isTRUE(code_telechargement)) {
    vapply(seq_len(nrow(resultat)), function(i) {
      generer_code_telechargement(
        resultat[i, , drop = FALSE], valider = infosDonnees, entries = entries
      )
    }, character(1))
  } else {
    rep(NA_character_, nrow(resultat))
  }
  rownames(resultat) <- NULL
  resultat[, names(schema_recherche()), drop = FALSE]
}

# Generate code without executing it ----------------------------------------

#' @noRd
generer_code_telechargement <- function(resultat, date = NULL, vars = NULL,
                                        argsApi = NULL, valider = infosDonnees,
                                        entries = NULL) {
  if (!nrow(resultat)) return(NA_character_)
  requis <- c("nom_court", "disponible_telechargement", "api_rest")
  if (!all(requis %in% names(resultat))) return(NA_character_)
  nom <- resultat$nom_court[[1]]
  if (is.na(nom) || !nzchar(nom) ||
      !isTRUE(resultat$disponible_telechargement[[1]])) {
    return(NA_character_)
  }
  if (!grepl("^[A-Za-z0-9_.-]+$", nom)) return(NA_character_)
  if (!is.null(date) && (length(date) != 1L || is.na(date))) return(NA_character_)
  if (!is.null(vars) && (!is.character(vars) || anyNA(vars) || any(!nzchar(vars)))) {
    return(NA_character_)
  }
  if (!is.null(argsApi) && (!is.list(argsApi) || anyNA(names(argsApi)) ||
                            any(!nzchar(names(argsApi))) || anyNA(unlist(argsApi)))) {
    return(NA_character_)
  }
  if ((isTRUE(resultat$api_rest[[1]]) || is.na(resultat$api_rest[[1]])) &&
      (is.null(argsApi) || !length(argsApi))) {
    return(NA_character_)
  }
  if (isTRUE(resultat$date_ref_suspecte[[1]])) {
    # 1900-01-01 is an observed Melodi sentinel, not a reliable observation
    # period. Do not propose a download vintage until its meaning is clarified.
    return(NA_character_)
  }

  if (!is.null(entries)) {
    ancien_catalogue <- ld_cache_env$ld
    on.exit(ld_cache_env$ld <- ancien_catalogue, add = TRUE)
    ld_cache_env$ld <- entries
  }
  validation <- tryCatch(
    valider(nom, date = date, silencieux = TRUE),
    error = function(e) NULL
  )
  if (is.null(validation)) return(NA_character_)
  if (is.list(validation)) {
    if ("disponible" %in% names(validation) && !isTRUE(validation$disponible)) {
      return(NA_character_)
    }
    # For REST APIs, date is a query parameter, not a catalogue vintage.
    if (!isTRUE(validation$api_rest) && !is.null(date) &&
        (is.null(validation$date_ref) || length(validation$date_ref) != 1L)) {
      return(NA_character_)
    }
  }

  arguments <- list(donnees = nom)
  if (!is.null(date) && as.character(date) == "1900-01-01") return(NA_character_)
  if (isTRUE(resultat$api_rest[[1]]) && !is.null(date)) {
    # For REST APIs, date is a query parameter. It is included only when the
    # caller explicitly supplies API arguments; no observation period is inferred.
    arguments$date <- date
  } else if (!is.null(date)) {
    arguments$date <- date
  }
  if (!is.null(vars)) arguments$vars <- vars
  if (!is.null(argsApi)) arguments$argsApi <- argsApi
  literals <- vapply(arguments, function(x) {
    paste(deparse(x), collapse = " ")
  }, character(1))
  paste0(
    "doremifasol::telechargerDonnees(",
    paste(names(arguments), "=", literals, collapse = ", "), ")"
  )
}
