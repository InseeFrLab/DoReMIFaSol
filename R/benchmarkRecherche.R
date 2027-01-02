# Benchmark reproductible des moteurs de recherche ---------------------------

#' @noRd
recherche_catalogue_original <- function(recherche = "",nombre = 10L,entries = ld_complet()) {
  if (!is.character(recherche) || length(recherche) != 1L || is.na(recherche)) stop("Invalid query")
  if (!is.numeric(nombre) || length(nombre) != 1L || is.na(nombre) || nombre < 1 || nombre > 20) stop("Invalid n")
  if (!length(entries)) return(data.frame(nom=character(),libelle=character(),collection=character(),date_ref=character(),disponible=logical(),melodi=logical()))
  catalogue <- listToDf(entries,vars=c("nom","libelle","collection","date_ref","disponible","melodi"))
  if (nzchar(trimws(recherche))) {
    texte_catalogue <- vapply(entries,function(x) {
      paste(c(x$nom,x$libelle,x$collection,unlist(x$label_col,recursive=TRUE,use.names=FALSE),unlist(x$long_col,recursive=TRUE,use.names=FALSE),unlist(x$val_col,recursive=TRUE,use.names=FALSE)),collapse=" ")
    },character(1))
    texte_catalogue <- normaliser_texte(texte_catalogue)
    termes <- setdiff(strsplit(normaliser_texte(recherche)," +")[[1]],c("a","au","aux","de","des","du","en","et","la","le","les","par","pour","sur","un","une"))
    termes <- termes[nzchar(termes)]
    if(length(termes)) {
      score <- vapply(strsplit(texte_catalogue," +"),function(mots)as.integer(sum(unique(termes)%in%mots)),integer(1))
      conserver <- which(score>0)
      if(length(conserver)) {
        ordre <- order(-score[conserver],catalogue$nom[conserver])
        catalogue <- catalogue[conserver[ordre],,drop=FALSE]
      } else catalogue <- catalogue[integer(),,drop=FALSE]
    } else catalogue <- catalogue[integer(),,drop=FALSE]
  }
  if(nrow(catalogue)>0) catalogue <- catalogue[seq_len(min(as.integer(nombre),nrow(catalogue))),,drop=FALSE]
  catalogue$date_ref <- as.character(catalogue$date_ref)
  catalogue
}

# Calcule les métriques sur des identifiants uniques, dans l'ordre du moteur.
benchmark_metrics <- function(resultat, moteur, attendus, n = 5L) {
  colonne_nom <- if (moteur == "original") "nom" else "nom_court"
  colonne_usable <- if (moteur == "original") "disponible" else "disponible_telechargement"
  noms <- if (!is.null(resultat) && colonne_nom %in% names(resultat)) {
    toupper(as.character(resultat[[colonne_nom]]))
  } else {
    character()
  }
  garder <- !is.na(noms) & nzchar(noms) & !duplicated(noms)
  resultat <- resultat[garder, , drop = FALSE]
  noms <- noms[garder]
  if (length(noms) > n) {
    resultat <- utils::head(resultat, n)
    noms <- utils::head(noms, n)
  }

  pertinent <- noms %in% attendus
  premier <- which(pertinent)[1]
  utilisables <- if (length(noms) && colonne_usable %in% names(resultat)) {
    mean(!is.na(resultat[[colonne_usable]]) & resultat[[colonne_usable]])
  } else {
    NA_real_
  }
  non_resolus <- if (length(noms) && "statut_resolution" %in% names(resultat)) {
    sum(resultat$statut_resolution == "non_resolu", na.rm = TRUE) / length(noms)
  } else {
    NA_real_
  }
  repli_local <- if (length(noms) && "diagnostic" %in% names(resultat)) {
    any(grepl("repli local", resultat$diagnostic, fixed = TRUE), na.rm = TRUE)
  } else {
    FALSE
  }

  list(
    n = length(noms),
    precision5 = if (length(noms)) sum(pertinent) / length(noms) else 0,
    rappel5 = if (length(attendus)) sum(pertinent) / length(attendus) else NA_real_,
    mrr = if (length(premier) && !is.na(premier)) 1 / premier else 0,
    premier_rang = if (length(premier) && !is.na(premier)) as.integer(premier) else NA_integer_,
    utilisables = utilisables,
    non_resolus = non_resolus,
    repli_local = repli_local
  )
}

#' @noRd
benchmark_synthese <- function(resultats) {
  evaluees <- resultats[!is.na(resultats$rappel5), , drop = FALSE]
  if (!nrow(evaluees)) return(data.frame())
  aggregate(
    cbind(precision5, rappel5, mrr, temps_secondes) ~ moteur,
    evaluees,
    function(x) mean(x, na.rm = TRUE)
  )
}

#' @noRd
benchmark_recherche <- function(corpus, entries = ld_complet(), client = NULL, n = 5L) {
  if (!is.data.frame(corpus) || !nrow(corpus) ||
      !all(c("id", "question", "attendus") %in% names(corpus))) {
    stop("Invalid corpus")
  }
  if (!is.numeric(n) || length(n) != 1L || is.na(n) || n < 1 || n > 20 ||
      n != as.integer(n)) {
    stop("Invalid n")
  }
  n <- as.integer(n)
  resultats <- list()
  if (!is.null(client) && is.function(client$connect)) {
    tryCatch(client$connect(), error = function(e) NULL)
  }

  for (i in seq_len(nrow(corpus))) {
    question <- corpus$question[[i]]
    attendus <- toupper(strsplit(corpus$attendus[[i]] %||% "", ";", fixed = TRUE)[[1]])
    attendus <- attendus[!is.na(attendus) & nzchar(trimws(attendus))]
    attendus <- trimws(attendus)

    for (moteur in c("original", "local", "hybride")) {
      debut <- proc.time()[["elapsed"]]
      erreur <- NA_character_
      resultat <- tryCatch({
        if (moteur == "original") {
          recherche_catalogue_original(question, n, entries)
        } else {
          arguments <- list(
            question, n = n, moteur = moteur, entries = entries,
            code_telechargement = FALSE
          )
          if (moteur == "hybride" && !is.null(client)) arguments$client <- client
          do.call(rechercherDonnees, arguments)
        }
      }, error = function(e) {
        erreur <<- conditionMessage(e)
        NULL
      })
      temps <- proc.time()[["elapsed"]] - debut
      metriques <- benchmark_metrics(resultat, moteur, attendus, n = n)
      resultats[[length(resultats) + 1L]] <- do.call(data.frame, c(
        list(id = corpus$id[[i]], question = question, moteur = moteur),
        metriques,
        list(
          temps_secondes = temps, erreur = erreur,
          stringsAsFactors = FALSE
        )
      ))
    }
  }
  do.call(rbind, resultats)
}
