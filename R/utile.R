# FONCTIONS AUXILIAIRES NON EXPORTÉES

# Environnement de cache (créé au build, donc modifiable à runtime)
ld_cache_env <- new.env()

# ld_complet -------------------------------------------------------------

#' Charge le catalogue complet (statique + Melodi) de manière lazy
#'
#' À la première utilisation, récupère le catalogue Melodi depuis le SSP Cloud
#' et le fusionne avec le catalogue statique empaqueté dans le package.
#' Le résultat est mis en cache pour les appels suivants.
#'
#' @return un objet list (le catalogue complet)
#'
#' @keywords internal
ld_complet <- function() {
  if (is.null(ld_cache_env$ld)) {
    ld_cache_env$ld <- get("ld", envir = asNamespace("doremifasol"))
    if (curl::has_internet()) {
      ld_melodi <- tryCatch(
        recupererMelodi("https://minio.lab.sspcloud.fr/pierrelamarche/melodi/liste_donnees.json"),
        error = function(e) {
          packageStartupMessage("Le catalogue Melodi n'a pas pu \u00eatre t\u00e9l\u00e9charg\u00e9.\n", e$message)
          list()
        }
      )
      ld_cache_env$ld <- c(ld_cache_env$ld, ld_melodi)
    }
  }
  ld_cache_env$ld
}

# infoDonnees -------------------------------------------------------------

#' Recherche ligne d'informations dans liste_donnees
#'
#' À partir de l'identifiant et d'une éventuelle date, isole la ligne de
#' [`liste_donnees`] correspondante.
#' 
#' La fonction retourne une erreur si aucune ligne ne correspond. Elle suggère
#' dans ce cas des noms d'identifiants proches et les millésimes disponibles si
#' l'année doit être spécifiée.
#'
#' @inheritParams telechargerFichier
#' @param silencieux mettre à `TRUE` pour ne pas afficher les messages.
#'
#' @return Une unique ligne de `liste_donnees` (sous forme de list).
#' 
#' @keywords internal

infosDonnees <- function(donnees, date = NULL, silencieux = FALSE) {

  if (length(donnees) != 1 || is.na(donnees)) {
    stop("Le param\u00e8tre donnees doit \u00eatre un identifiant unique.")
  }
  donnees <- toupper(donnees) # pour rendre insensible à la casse
  ld_c <- ld_complet()
  liste_nom <- toupper(vapply(ld_c, `[[`, "nom", FUN.VALUE = character(1)))
  res <- ld_c[liste_nom == donnees]

  # 1 - identifiant introuvable

  if (!length(res)) {

    # cherche des identifiants proches (distance de Levenshtein)
    dist <- utils::adist(liste_nom, donnees)[ , 1]
    suggestions <- liste_nom[dist < 4] # 3 fautes de frappe max
    suggestions_quote <- paste0('"', unique(suggestions), '"')

    stop(
      "Le param\u00e8tre donnees est mal sp\u00e9cifi\u00e9, la valeur n'est pas r\u00e9f\u00e9renc\u00e9e.",
      "\n  Nom(s) proche(s) : ", if (length(suggestions)) toString(suggestions_quote) else "aucun"
    )

  }

  if (!is.null(date) && (length(date) != 1 || is.na(date))) {
    stop("La date sp\u00e9cifi\u00e9e est invalide.")
  }

  # Pour les API, date est un param\u00e8tre de requ\u00eate et non un mill\u00e9sime
  # du catalogue.
  if (length(res) == 1 && isTRUE(res[[1]]$api_rest)) return(res[[1]])

  # 2 - gestion millésimes

  possible <- millesimesDisponibles(donnees)
  dates_possibles <- lapply(res, function(x) {
    if (is.null(x$date_ref)) return(as.Date(NA))
    if (inherits(x$date_ref, "Date")) return(x$date_ref)
    if (is.numeric(x$date_ref)) {
      return(as.Date(x$date_ref, origin = "1970-01-01"))
    }
    as.Date(x$date_ref)
  })
  dates_possibles <- do.call(c, dates_possibles)

  if (is.null(date)) {
    if (length(res) > 1) {
      stop(
        "Il faut sp\u00e9cifier une date de r\u00e9f\u00e9rence pour ces donn\u00e9es.\n",
        "  Valeurs possibles : ", toString(sort(possible))
      )
    }
    return(res[[1]])
  }

  date_est_annee <- FALSE
  if (inherits(date, "Date")) {
    date_demande <- date
  } else {
    date_texte <- as.character(date)
    if (tolower(date_texte) == "dernier") {
      if (!length(dates_possibles) || all(is.na(dates_possibles))) {
        stop("Aucune date de r\u00e9f\u00e9rence n'est disponible pour ces donn\u00e9es.")
      }
      date_demande <- max(dates_possibles, na.rm = TRUE)
      if (!silencieux) {
        message(
          "S\u00e9lection automatique des donn\u00e9es les plus r\u00e9centes ",
          "(date = ", as.character(date_demande), ")."
        )
      }
    } else if (grepl("^[0-9]{4}$", date_texte)) {
      date_est_annee <- TRUE
    } else {
      date_demande <- as.Date(date_texte, format = "%d/%m/%Y")
      if (is.na(date_demande)) {
        date_demande <- as.Date(date_texte, format = "%Y-%m-%d")
      }
      if (is.na(date_demande)) {
        date_demande <- as.Date(date_texte, format = "%Y/%m/%d")
      }
      if (is.na(date_demande)) stop("La date sp\u00e9cifi\u00e9e est invalide.")
    }
  }

  if (date_est_annee) {
    select <- which(format(dates_possibles, "%Y") == date_texte)
  } else {
    select <- which(dates_possibles == date_demande)
  }

  if (!length(select)) stop("La date sp\u00e9cifi\u00e9e n'est pas disponible.")
  if (length(select) > 1) {
    stop("Donn\u00e9es infra-annuelles a priori. Mieux sp\u00e9cifier la date de r\u00e9f\u00e9rence.")
  }

  res[[select]]

}

# listToDf -------------------------------------------------------------
#' 
#' Transforme une liste (typiquement `ld`) en data.frame
#' 
#' Objectif : ne pas créer une dépendance à `dplyr` et la fonction `bind_rows`, bien que du point de vue computationel, la fonction créée ici soit bien moins performante.
#'
#' @param liste un objet list à convertir en data.frame
#' @param vars optionnel, un vecteur de variables à récupérer
#'
#' @return Une data.frame
#' 
#' @keywords internal

listToDf <- function(liste, vars = NULL) {

  if (is.null(vars)) {
    vars_atom <- lapply(liste, function(x) names(x)[sapply(x, is.atomic)])
    vars <- unique(unlist(vars_atom))
  }
  
  vars_date <- lapply(liste, function(x) names(x)[sapply(x, inherits, "Date")])
  vars_date <-
    intersect(
      vars,
      unique(unlist(vars_date))
    )

  do.call(
    rbind,
    lapply(
      liste,
      function(x) {
        vars_manquantes <- setdiff(vars, names(x))
        x[vars_manquantes] <- NA
        x[vars_date] <- lapply(
          x[vars_date],
          function(x) if (length(x)) as.Date(x) else as.Date(NA)
        )
        data.frame(
          x[vars],
          stringsAsFactors = FALSE
        )
      }
    )
  )

}


#' recupererMelodi ----------------------------------------------------
#'
#' Objectif : récupérer sous forme de liste le catalogue de Mélodi traité sur le SSP Cloud
#'
#' @param url le lien vers le json généré sur le SSP Cloud
#'
#' @returns un objet list correspondant à la structure du json
#'
#' @keywords internal
recupererMelodi <- function(url) {
  requete_melodi <- httr2::req_perform(httr2::request(url))
  ld_melodi <- jsonlite::fromJSON(httr2::resp_body_string(requete_melodi),
                                  simplifyDataFrame = FALSE)
  ld_melodi <- lapply(ld_melodi, function(x) {
    within(x, {
      if (!is.null(x$date_ref))
        date_ref <- as.Date(date_ref, format = "%Y-%m-%d")
      if(!is.null(x$separateur))
        separateur <- paste0("quote(\"", separateur, "\")")
    })
  }
  )
  ld_melodi
}
