# Local catalogue and deterministic search -----------------------------------

# This file does not depend on ellmer. The local catalogue remains the source
# of truth for identifiers and download availability.

catalogue_texte <- function(x, champ) {
  if (!is.list(x)) return(character())
  valeur <- x[[champ]]
  if (is.null(valeur) || !length(valeur)) return(character())
  if (is.list(valeur)) {
    valeur <- unlist(valeur, recursive = TRUE, use.names = FALSE)
  }
  valeur <- as.character(valeur)
  valeur[!is.na(valeur) & nzchar(valeur)]
}

catalogue_scalar <- function(x, champ, defaut = "") {
  if (!is.list(x)) return(defaut)
  valeur <- x[[champ]]
  if (is.null(valeur) || length(valeur) != 1L) return(defaut)
  valeur <- valeur[[1]]
  if (!is.atomic(valeur) || length(valeur) != 1L || is.na(valeur)) return(defaut)
  as.character(valeur)
}

catalogue_links <- function(x) {
  if (!is.list(x)) return(character())
  valeurs <- unlist(x[c("lien", "url_documentation")],
                    recursive = TRUE, use.names = FALSE)
  valeurs <- as.character(valeurs)
  valeurs <- valeurs[!is.na(valeurs) & grepl("^https?://", valeurs)]
  unique(valeurs)
}

catalogue_date <- function(x) {
  if (!is.list(x)) return(NA_character_)
  valeur <- x$date_ref
  if (is.null(valeur) || length(valeur) != 1L || is.na(valeur[[1]])) {
    return(NA_character_)
  }
  if (inherits(valeur, "Date")) return(as.character(valeur[[1]]))
  if (is.numeric(valeur[[1]])) {
    date <- suppressWarnings(as.Date(valeur[[1]], origin = "1970-01-01"))
  } else {
    date <- suppressWarnings(as.Date(as.character(valeur[[1]])))
  }
  if (is.na(date)) return(NA_character_)
  as.character(date)
}

catalogue_documentation <- function(x) {
  if (!is.list(x)) return(FALSE)
  isTRUE(x$melodi) || length(catalogue_texte(x, "url_documentation")) > 0L ||
    any(!vapply(list(x$label_col, x$long_col, x$val_col), is.null, logical(1)))
}

catalogue_vide <- function() {
  data.frame(
    nom = character(), nom_normalise = character(), libelle = character(),
    collection = character(), millesimes = character(), millesimes_texte = character(),
    disponible_documentaire = logical(), disponible_telechargement = logical(),
    api_rest = logical(), liens = character(), source = character(),
    date_ref_suspecte = logical(), stringsAsFactors = FALSE
  )
}

#' Normalize and group catalogue entries by identifier
#'
#' @noRd
catalogue_normaliser <- function(entries, source_indices = NULL) {
  if (!is.list(entries)) stop("The catalogue must be a list.", call. = FALSE)
  if (is.null(source_indices)) source_indices <- seq_along(entries)
  if (length(entries) != length(source_indices)) {
    stop("source_indices must match the catalogue entries.", call. = FALSE)
  }
  if (!length(entries)) return(catalogue_vide())

  noms <- vapply(entries, function(x) catalogue_scalar(x, "nom", ""), character(1))
  conserver <- which(!is.na(noms) & nzchar(noms))
  if (!length(conserver)) return(catalogue_vide())
  entries <- entries[conserver]
  source_indices <- source_indices[conserver]
  noms <- noms[conserver]
  groupes <- split(seq_along(entries), toupper(noms))

  records <- lapply(groupes, function(indices) {
    entrees <- entries[indices]
    dates <- unique(vapply(entrees, catalogue_date, character(1)))
    dates <- sort(dates[!is.na(dates)])
    liens <- unique(unlist(lapply(entrees, catalogue_links), use.names = FALSE))
    libelles <- vapply(entrees, function(x) catalogue_scalar(x, "libelle", ""), character(1))
    collections <- vapply(entrees, function(x) catalogue_scalar(x, "collection", ""), character(1))
    libelle <- libelles[nzchar(libelles)]
    collection <- collections[nzchar(collections)]
    if (length(libelle) > 1L) libelle <- libelle[which.max(nchar(libelle))]
    data.frame(
      nom = catalogue_scalar(entrees[[1]], "nom", ""),
      nom_normalise = toupper(catalogue_scalar(entrees[[1]], "nom", "")),
      libelle = if (length(libelle)) libelle[[1]] else "",
      collection = if (length(collection)) collection[[1]] else "",
      millesimes = paste(dates, collapse = ";"),
      millesimes_texte = paste(dates, collapse = ";"),
      disponible_documentaire = any(vapply(entrees, catalogue_documentation, logical(1))),
      disponible_telechargement = any(vapply(entrees, function(x) {
        is.list(x) && isTRUE(x$disponible)
      }, logical(1))),
      api_rest = any(vapply(entrees, function(x) is.list(x) && isTRUE(x$api_rest), logical(1))),
      liens = paste(liens, collapse = ";"),
      source = paste(source_indices[indices], collapse = ";"),
      date_ref_suspecte = any(dates == "1900-01-01"),
      stringsAsFactors = FALSE
    )
  })
  resultat <- do.call(rbind, records)
  premier_source <- vapply(resultat$source, function(x) {
    as.integer(strsplit(x, ";", fixed = TRUE)[[1]][1])
  }, integer(1))
  resultat <- resultat[order(premier_source), , drop = FALSE]
  rownames(resultat) <- NULL
  resultat
}

normaliser_texte <- function(x) {
  x <- tolower(enc2utf8(as.character(x)))
  accents <- c(
    "\u00e0" = "a", "\u00e1" = "a", "\u00e2" = "a", "\u00e4" = "a", "\u00e3" = "a", "\u00e5" = "a",
    "\u00e7" = "c", "\u00e8" = "e", "\u00e9" = "e", "\u00ea" = "e", "\u00eb" = "e",
    "\u00ec" = "i", "\u00ed" = "i", "\u00ee" = "i", "\u00ef" = "i", "\u00f1" = "n",
    "\u00f2" = "o", "\u00f3" = "o", "\u00f4" = "o", "\u00f6" = "o", "\u00f5" = "o",
    "\u00f9" = "u", "\u00fa" = "u", "\u00fb" = "u", "\u00fc" = "u", "\u00fd" = "y", "\u00ff" = "y"
  )
  for (accent in names(accents)) {
    x <- gsub(accent, accents[[accent]], x, fixed = TRUE, useBytes = TRUE)
  }
  x <- gsub("\u0153", "oe", x, fixed = TRUE, useBytes = TRUE)
  x <- gsub("\u00e6", "ae", x, fixed = TRUE, useBytes = TRUE)
  x[is.na(x)] <- ""
  trimws(gsub("[^a-z0-9]+", " ", x))
}

mots_recherche <- function(x) {
  mots <- strsplit(normaliser_texte(x), "[[:space:]]+")[[1]]
  stop_mots <- c(
    "a", "au", "aux", "de", "des", "du", "en", "et", "la", "le", "les",
    "par", "pour", "sur", "un", "une", "dans", "avec", "entre", "chez",
    "sans", "plus", "mois", "annee", "donnees", "donnee"
  )
  termes <- unique(mots[nzchar(mots) & !mots %in% stop_mots])
  if (!length(termes)) termes <- unique(mots[nzchar(mots)])
  termes
}

catalogue_champ_texte <- function(entries, champ) {
  vapply(entries, function(x) {
    if (!is.list(x)) return("")
    paste(catalogue_texte(x, champ), collapse = " ")
  }, character(1))
}

#' Structured search in the local catalogue
#'
#' @noRd
recherche_catalogue_structuree <- function(recherche = "", nombre = 10L,
                                           entries = ld_complet()) {
  if (!is.character(recherche) || length(recherche) != 1L || is.na(recherche)) {
    stop("Search must be a single character string.", call. = FALSE)
  }
  if (!is.numeric(nombre) || length(nombre) != 1L || is.na(nombre) ||
      nombre < 1 || nombre > 20 || nombre != as.integer(nombre)) {
    stop("The number of results must be an integer between 1 and 20.", call. = FALSE)
  }
  catalogue <- catalogue_normaliser(entries)
  if (!nrow(catalogue)) {
    catalogue$score_local <- numeric()
    catalogue$rang_local <- integer()
    return(catalogue)
  }
  catalogue$score_local <- NA_real_
  catalogue$rang_local <- NA_integer_
  if (!nzchar(trimws(recherche))) {
    catalogue$score_local <- 0
    catalogue$rang_local <- seq_len(nrow(catalogue))
    return(catalogue[seq_len(min(as.integer(nombre), nrow(catalogue))), , drop = FALSE])
  }

  termes <- mots_recherche(recherche)
  if (!length(termes)) return(catalogue[integer(), , drop = FALSE])
  requete_normalisee <- normaliser_texte(recherche)
  champs <- c(nom = 12, libelle = 6, collection = 3,
              label_col = 2, long_col = 2, val_col = 1)
  textes <- lapply(names(champs), function(champ) {
    normaliser_texte(catalogue_champ_texte(entries, champ))
  })
  names(textes) <- names(champs)

  scores <- vapply(seq_len(nrow(catalogue)), function(i) {
    indices <- as.integer(strsplit(catalogue$source[[i]], ";", fixed = TRUE)[[1]])
    score <- 0
    for (champ in names(champs)) {
      texte <- paste(textes[[champ]][indices], collapse = " ")
      correspondances <- sum(vapply(termes, function(terme) {
        grepl(terme, texte, fixed = TRUE)
      }, logical(1)))
      score <- score + champs[[champ]] * correspondances
      if (champ == "nom" &&
          requete_normalisee == normaliser_texte(catalogue$nom[[i]])) {
        score <- score + 1000
      }
      if (champ == "libelle" &&
          requete_normalisee == normaliser_texte(catalogue$libelle[[i]])) {
        score <- score + 40
      }
      if (champ == "libelle" && nzchar(requete_normalisee) &&
          grepl(requete_normalisee, texte, fixed = TRUE)) {
        score <- score + 20
      }
    }
    score
  }, numeric(1))

  garder <- which(scores > 0)
  if (!length(garder)) return(catalogue[integer(), , drop = FALSE])
  garder <- garder[order(-scores[garder], catalogue$nom_normalise[garder])]
  catalogue <- catalogue[garder, , drop = FALSE]
  catalogue$score_local <- scores[garder]
  exact <- which(normaliser_texte(catalogue$nom) == requete_normalisee)
  if (length(exact)) {
    catalogue <- catalogue[c(exact, setdiff(seq_len(nrow(catalogue)), exact)), , drop = FALSE]
  }
  catalogue$rang_local <- seq_len(nrow(catalogue))
  catalogue[seq_len(min(as.integer(nombre), nrow(catalogue))), , drop = FALSE]
}

#' Index official Melodi file URLs by dataset identifier
#'
#' @noRd
index_melodi <- function(entries = ld_complet()) {
  pattern <- "^https://api\\.insee\\.fr/melodi/file/([^/]+)/([^/]+)/?$"
  resultat <- list()
  for (i in seq_along(entries)) {
    liens <- catalogue_links(entries[[i]])
    liens <- liens[grepl(pattern, liens)]
    if (!length(liens)) next
    parties <- regmatches(liens, regexec(pattern, liens))
    dataset_ids <- toupper(vapply(parties, `[[`, character(1), 2L))
    for (dataset_id in unique(dataset_ids)) {
      resultat[[dataset_id]] <- unique(c(resultat[[dataset_id]], i))
    }
  }
  resultat
}

#' Resolve an MCP identifier using only documented local relations
#'
#' @noRd
resoudre_reference_mcp <- function(identifiant, entries = ld_complet(), index = NULL) {
  if (!is.character(identifiant) || length(identifiant) != 1L ||
      is.na(identifiant) || !nzchar(trimws(identifiant))) {
    stop("The MCP dataset identifier must be a nonempty string.", call. = FALSE)
  }
  if (!is.list(entries)) stop("The catalogue must be a list.", call. = FALSE)
  identifiant <- toupper(identifiant)
  noms <- toupper(vapply(entries, function(x) catalogue_scalar(x, "nom", ""), character(1)))
  exact <- which(noms == identifiant)
  if (is.null(index)) index <- index_melodi(entries)
  url_indices <- index[[identifiant]]
  if (is.null(url_indices)) url_indices <- integer()
  indices <- unique(c(exact, url_indices))
  if (!length(indices)) {
    return(list(
      statut = "non_resolu", methode = NA_character_,
      justification = "No exact local identifier or official Melodi URL match.",
      candidats = catalogue_vide(), identifiant_mcp = identifiant
    ))
  }

  candidats <- catalogue_normaliser(entries[indices], source_indices = indices)
  Methode <- vapply(seq_len(nrow(candidats)), function(i) {
    source <- as.integer(strsplit(candidats$source[[i]], ";", fixed = TRUE)[[1]])
    if (any(source %in% exact)) "exact_identifier" else "melodi_dataset_url"
  }, character(1))
  justification <- ifelse(
    Methode == "exact_identifier",
    "Correspondance exacte de l'identifiant local.",
    "Le segment dataset_id de l'URL Melodi officielle correspond a l'identifiant MCP."
  )
  candidats$methode_rapprochement <- Methode
  candidats$justification_rapprochement <- justification
  list(
    statut = "resolu", methode = Methode[[1]], justification = justification[[1]],
    candidats = candidats, identifiant_mcp = identifiant
  )
}

# JSON compatibility wrapper for the existing ellmer tool -------------------

recherche_catalogue <- function(recherche = "", nombre = 10L) {
  if (!is.character(recherche) || length(recherche) != 1L || is.na(recherche)) {
    stop("Search must be a single character string.", call. = FALSE)
  }
  if (!is.numeric(nombre) || length(nombre) != 1L || is.na(nombre) ||
      nombre < 1 || nombre > 20 || nombre != as.integer(nombre)) {
    stop("The number of results must be an integer between 1 and 20.", call. = FALSE)
  }
  # Compatibility with the original ellmer tool: an empty query returned [].
  if (!nzchar(trimws(recherche))) {
    return(jsonlite::toJSON(list(), auto_unbox = TRUE))
  }
  resultat <- recherche_catalogue_structuree(recherche, nombre)
  if (!nrow(resultat)) return(jsonlite::toJSON(list(), auto_unbox = TRUE))
  lignes <- lapply(seq_len(nrow(resultat)), function(i) {
    dates <- if (nzchar(resultat$millesimes[[i]])) {
      strsplit(resultat$millesimes[[i]], ";", fixed = TRUE)[[1]]
    } else character()
    list(
      nom = resultat$nom[[i]], libelle = resultat$libelle[[i]],
      collection = resultat$collection[[i]],
      date_ref = if (length(dates)) dates[[1]] else NULL,
      disponible = resultat$disponible_telechargement[[i]],
      melodi = resultat$disponible_documentaire[[i]]
    )
  })
  jsonlite::toJSON(lignes, auto_unbox = TRUE, null = "null", na = "null")
}
