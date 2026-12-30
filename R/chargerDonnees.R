#' Charger les données téléchargées dans R
#'
#' @param telechargementFichier une liste contenant l'ensemble des informations nécessaires au chargement des données, créée en sortie de la fonction [`telechargerFichier`].
#' @param vars un vecteur de variables à importer, afin d'utiliser les ressources computationnelles avec parcimonie. Par défaut NULL, ce qui signifie que l'ensemble des variables disponibles sont chargées.
#' @param ... des paramètres additionnels pour l'importation des données
#' 
#' @details 
#' Les données mises à disposition sont en général des tables de taille raisonnable, qui peuvent être chargées sans problème en mémoire sur un large spectre de machines. Néanmoins, pour certaines données (telles celles du Recensement de Population ou encore SIRENE), les données sont très volumineuses et exigent donc des machines très performantes. L'utilisateur a donc la possibilité de choisir les variables qui l'intéressent et de ne charger que ces dernières en mémoire, de manière à être parcimonieux.
#'
#' @return un objet data.frame contenant les données téléchargées (sauf dans le cas des données téléchargées depuis les API, pour lesquelles ce sont généralement des listes contenant les différents objets data.frames).
#' @export
#'
#' @examples \dontrun{
#' dl_bpe <- telechargerFichier(donnees = "BPE_ENS")
#' bpe <- chargerDonnees(dl_bpe)}
chargerDonnees <- function(telechargementFichier, vars = NULL, ...) {

  ## check download has worked
  if (is.null(telechargementFichier$result)) {
    if (!is.null(telechargementFichier$message)) {
      stop("Le t\u00e9l\u00e9chargement a rencontr\u00e9 un probl\u00e8me : erreur ", telechargementFichier$message)
    } else if (identical(telechargementFichier$type, "json") &&
               length(telechargementFichier$argsImport$fichier) &&
               file.exists(telechargementFichier$argsImport$fichier[1])) {
      json <- lire_json_api(telechargementFichier$argsImport$fichier[1])
      verifier_statut_json(json)
    }
    stop("Le t\u00e9l\u00e9chargement a rencontr\u00e9 un probl\u00e8me.")
  }
  
  ## unzip if necessary
  if (telechargementFichier$zip) {
    nomFichier <- telechargementFichier$fileArchive
    dossier_unz <- dirname(nomFichier)
    if (!endsWith(nomFichier, ".zip")) {
      stop("Le fichier t\u00e9l\u00e9charg\u00e9 n'est pas une archive zip.")
    } else {
      if (!telechargementFichier$big_zip) {
        unzipped <- unzip(nomFichier, exdir = dossier_unz)
      } else {
        unzipped <- file.path(dossier_unz, unzip(nomFichier, list = TRUE)$Name)
        err_unz <- try(unzip(nomFichier, exdir = dossier_unz, unzip = "unzip"), silent = TRUE)
        if (inherits(err_unz, "try-error"))
          stop("\u00c9chec de la d\u00e9compression du fichier zip.\n", attr(err_unz, "condition")$message)
      }
    }
    # supprime fichiers décompressés (même en cas de plantage)
    on.exit(unlink(unzipped))
    ## check the dl file exists
    if (!file.exists(nomFichier))
      stop("Le fichier t\u00e9l\u00e9charg\u00e9 est introuvable.")
  }

  fichierAImporter <-
    switch(
      telechargementFichier$type,
      "csv"  = telechargementFichier$argsImport$file,
      "parquet" = telechargementFichier$argsImport$file,
      "json" = telechargementFichier$argsImport$fichier,
      telechargementFichier$argsImport$path # (autres extensions)
    )

  ## check the file to import exists
  if (!length(fichierAImporter) || !all(file.exists(fichierAImporter)))
    stop("Le fichier de donn\u00e9es est introuvable.")
  ## import data
  if (telechargementFichier$type == "csv") {
    if (!is.null(vars)) {
      # Conserver les types d\u00e9clar\u00e9s dans le catalogue et ne deviner
      # que les colonnes pour lesquelles aucun type n'est disponible.
      cols <- telechargementFichier$argsImport$col_types
      if (inherits(cols, "col_spec")) cols <- cols$cols
      if (!is.list(cols)) cols <- list()
      listvar <- lapply(vars, function(x) {
        if (!is.null(cols[[x]])) cols[[x]] else readr::col_guess()
      })
      names(listvar) <- vars
      colsOnly <- readr::cols_only()
      colsOnly$cols <- listvar
      telechargementFichier$argsImport[["col_types"]] <- colsOnly
    }
    res <- as.data.frame(do.call(readr::read_delim, c(telechargementFichier$argsImport, ...))) 
  } else if (telechargementFichier$type == "xls") {
    if (!is.null(telechargementFichier$argsImport$sheet)) {
      res <- as.data.frame(do.call(readxl::read_xls, c(telechargementFichier$argsImport, ...)))
    } else {
      onglets <- readxl::excel_sheets(telechargementFichier$argsImport$path)
      res_int <- lapply(intersect(onglets, toupper(onglets)), function(x) {
        telechargementFichier$argsImport[["sheet"]] <- x
        table <- do.call(readxl::read_xls, c(telechargementFichier$argsImport, ...))
        table$onglet <- x
        return(table)
      })
      res <- as.data.frame(do.call(rbind, res_int))
    }
  } else if (telechargementFichier$type == "xlsx") {
    if (!is.null(telechargementFichier$argsImport$sheet) && telechargementFichier$argsImport$sheet != "__MELODI__") {
      res <- as.data.frame(do.call(readxl::read_xlsx, c(telechargementFichier$argsImport, ...)))
      } else {
      onglets <- readxl::excel_sheets(telechargementFichier$argsImport$path)
      if (!is.null(telechargementFichier$argsImport$sheet) && telechargementFichier$argsImport$sheet == "__MELODI__"){
        onglets <- onglets[!onglets %in% c("M\u00e9tadonn\u00e9es", "Documentation")]
      } else {
        onglet <- intersect(onglets, toupper(onglets))
      }
      res_int <- lapply(onglets, function(x) {
        telechargementFichier$argsImport[["sheet"]] <- x
        table <- do.call(readxl::read_xlsx, c(telechargementFichier$argsImport, ...))
        table$onglet <- x
        return(as.data.frame(table))
      })
      #res <- as.data.frame(do.call(rbind, res_int))
      res <- res_int
      names(res) <- onglets
    }
    } else if (telechargementFichier$type == "json") {
    if (!is.null(vars))
      warning("Il n'est pas possible de filtrer les variables charg\u00e9es en m\u00e9moire sur le format JSON pour le moment.")
    res <- do.call(chargerDonneesJson, telechargementFichier$argsImport)
  } else if (telechargementFichier$type == "parquet") {
    if (!requireNamespace("arrow", quietly = TRUE))
      stop("Le package 'arrow' est n\u00e9cessaire pour charger les fichiers parquet.")
    if (!is.null(vars))
      telechargementFichier$argsImport$col_select <- vars
    res <- do.call(arrow::read_parquet, telechargementFichier$argsImport)
  } else stop("Type de fichier inconnu")

  # ajout attribut source (pour data.frames hors API)
  if (is.data.frame(res)) {
    class(res) <- c("insee_data_frame", class(res))
    attr_url <- sub("fichier/([0-9]+)/.+$", "\\1", telechargementFichier$lien)
    if (telechargementFichier$collection == "GEOGRAPHIE" || substr(telechargementFichier$nom, 1, 8) == "DECES_20") {
      # url différente pour COG, aires urbaines et décès
      attr_url <- sub("/statistiques/", "/information/", attr_url)
    }
    attr(res, "source") <-
      list(
        producteur = "Institut National de la Statistique et des \u00c9tudes \u00c9conomiques (Insee)",
        url = attr_url,
        infos_diffusion = "https://www.insee.fr/fr/information/1300614"
      )
  }
  
  return(res)

}

lire_json_api <- function(fichier) {
  json <- tryCatch(
    jsonlite::read_json(fichier),
    error = function(e) {
      stop("Impossible de lire la r\u00e9ponse JSON API (", fichier,
           ") : ", e$message, call. = FALSE)
    }
  )
  if (!is.list(json) || is.null(json$header) ||
      length(json$header$statut) != 1 || is.na(json$header$statut)) {
    stop("R\u00e9ponse JSON API invalide : ", fichier, call. = FALSE)
  }
  json
}

verifier_statut_json <- function(json) {
  statut <- json$header$statut
  if (statut != 200) {
    message_api <- json$header$message
    if (length(message_api) != 1 || is.na(message_api)) {
      message_api <- "r\u00e9ponse API non r\u00e9ussie"
    }
    stop("Le t\u00e9l\u00e9chargement a rencontr\u00e9 un probl\u00e8me : erreur ",
         statut, " - ", message_api, call. = FALSE)
  }
  invisible(TRUE)
}

json_total_nul <- function(json) {
  total <- tryCatch(
    suppressWarnings(as.numeric(json$header$total)),
    error = function(e) NA_real_
  )
  length(total) == 1 && is.finite(total) && total == 0
}

rbind_or_empty <- function(x) {
  x <- Filter(Negate(is.null), x)
  if (!length(x)) return(data.frame())
  if (!all(vapply(x, is.data.frame, logical(1)))) {
    return(do.call(rbind, x))
  }
  if (length(x) == 1) return(x[[1]])

  # Aligner les colonnes permet de combiner des pages dont les enregistrements
  # ne contiennent pas exactement les m\u00eames champs.
  noms <- unique(unlist(lapply(x, names), use.names = FALSE))
  noms <- noms[!is.na(noms) & nzchar(noms)]
  x <- lapply(x, function(df) {
    for (nom in setdiff(noms, names(df))) {
      df[[nom]] <- rep(NA, nrow(df))
    }
    df[noms]
  })
  do.call(rbind, x)
}

enregistrements_vers_dataframe <- function(enregistrements, nombre_champs,
                                           champs_exclus = character()) {
  if (!length(enregistrements)) return(data.frame())

  # Conserver le sch\u00e9ma historique (les N premiers champs) tout en
  # retrouvant les champs absents d'un enregistrement particulier.
  champs <- unique(unlist(lapply(enregistrements, function(x) {
    if (!is.list(x) || is.null(names(x))) return(character())
    names(x)[seq_len(min(nombre_champs, length(x)))]
  }), use.names = FALSE))
  champs <- champs[!is.na(champs) & nzchar(champs)]
  champs <- setdiff(champs, champs_exclus)
  if (!length(champs)) {
    return(data.frame(row.names = seq_along(enregistrements)))
  }

  lignes <- lapply(enregistrements, function(x) {
    valeurs <- lapply(champs, function(champ) {
      valeur <- x[[champ]]
      if (is.null(valeur)) NA else valeur
    })
    names(valeurs) <- champs
    data.frame(valeurs, stringsAsFactors = FALSE, check.names = FALSE)
  })
  rbind_or_empty(lignes)
}

json_tables_vides <- function(nom) {
  switch(
    nom,
    SIRENE_SIREN = list(
      unitesExistantes = data.frame(),
      periodesUnitesLegales = data.frame()
    ),
    SIRENE_SIRET = list(
      etablissement = data.frame(),
      unitesExistantes = data.frame(),
      adresseEtablissement = data.frame(),
      adresse2Etablissement = data.frame(),
      periodesEtablissement = data.frame()
    ),
    SIRENE_SIRET_LIENS = data.frame(),
    stop("Type de donn\u00e9es JSON inconnu : ", nom)
  )
}

chargerDonneesJson <- function(fichier, nom = "SIRENE_SIREN") {

  if (length(nom) != 1 || is.na(nom) ||
      !nom %in% c("SIRENE_SIREN", "SIRENE_SIRET", "SIRENE_SIRET_LIENS")) {
    stop("Type de donn\u00e9es JSON inconnu : ", paste(nom, collapse = ", "))
  }

  champ_donnees <- switch(
    nom,
    SIRENE_SIREN = "unitesLegales",
    SIRENE_SIRET = "etablissements",
    SIRENE_SIRET_LIENS = "liensSuccession"
  )
  donnees <- do.call(
    c,
    lapply(fichier, function(x) {
      json <- lire_json_api(x)
      verifier_statut_json(json)
      page <- json[[champ_donnees]]
      if (is.null(page)) {
        if (json_total_nul(json)) return(list())
        stop("R\u00e9ponse JSON API incompl\u00e8te : ", x, call. = FALSE)
      }
      if (!is.list(page) ||
          (length(page) && !is.null(names(page)) && any(nzchar(names(page))))) {
        stop("R\u00e9ponse JSON API invalide : ", x, call. = FALSE)
      }
      if (!length(page) && !json_total_nul(json)) {
        total <- tryCatch(
          suppressWarnings(as.numeric(json$header$total)),
          error = function(e) NA_real_
        )
        if (length(total) == 1 && is.finite(total) && total > 0) {
          stop("R\u00e9ponse JSON API incompl\u00e8te : ", x, call. = FALSE)
        }
      }
      page
    })
  )

  if (!length(donnees)) return(json_tables_vides(nom))
  
  if (nom == "SIRENE_SIREN") {
    
    unitesExistantes <- enregistrements_vers_dataframe(
      donnees,
      18,
      champs_exclus = c(
        "periodesUniteLegale", "unitePurgeeUniteLegale",
        "activitePrincipaleNAF25UniteLegale"
      )
    )
    periodesUnitesLegales <- transformeListe(donnees, "siren", "periodesUniteLegale", 3)
    periodesUnitesLegales <- rbind_or_empty(periodesUnitesLegales)
    
    list(
      unitesExistantes = unitesExistantes,
      periodesUnitesLegales = periodesUnitesLegales
    )
    
  } else if (nom == "SIRENE_SIRET") {
    
    ## table etablissements
    etablissements <- enregistrements_vers_dataframe(
      donnees,
      11,
      champs_exclus = c(
        "uniteLegale", "adresseEtablissement", "adresse2Etablissement",
        "periodesEtablissement", "activitePrincipaleNAF25Etablissement"
      )
    )
    ## table unitesLegales
    unitesLegales <- transformeListe(donnees, c("siret", "siren"), "uniteLegale", 2)
    unitesLegales <- list(
      unitesExistantes = lapply(unitesLegales, function(x) if (is.null(x$unitePurgeeUniteLegale))
        return(x))
    )
    unitesLegales <- lapply(unitesLegales, function(x) rbind_or_empty(x))
    ## table adresseEtablissement
    adresseEtablissement <- transformeListe(donnees, c("siret", "siren"), "adresseEtablissement", 2)
    adresseEtablissement <- rbind_or_empty(adresseEtablissement)
    ## table adresse2Etablissement
    adresse2Etablissement <- transformeListe(donnees, c("siret", "siren"), "adresse2Etablissement", 2)
    adresse2Etablissement <- rbind_or_empty(adresse2Etablissement)
    ## table periodesEtablissement
    periodesEtablissement <- transformeListe(donnees, c("siret", "siren"), "periodesEtablissement", 3)
    periodesEtablissement <- rbind_or_empty(periodesEtablissement)

    list(
      etablissement         = etablissements,
      unitesExistantes      = unitesLegales$unitesExistantes,
      adresseEtablissement  = adresseEtablissement,
      adresse2Etablissement = adresse2Etablissement, 
      periodesEtablissement = periodesEtablissement
    )

  } else if (nom == "SIRENE_SIRET_LIENS") {
    
    # agrege sirets en alignant les champs pr\u00e9sents sur chaque page
    res <- enregistrements_vers_dataframe(donnees, Inf)
    
    # convertit date-time lorsqu'elles sont pr\u00e9sentes
    if (!is.null(res$dateLienSuccession)) {
      res$dateLienSuccession <- as.Date(res$dateLienSuccession)
    }
    if (!is.null(res$dateDernierTraitementLienSuccession)) {
      res$dateDernierTraitementLienSuccession <-
        as.POSIXct(
          res$dateDernierTraitementLienSuccession,
          format = "%Y-%m-%dT%H:%M:%S"
        )
    }
    
    res
    
  }

}

## liste de liste en data.frame
transformeListe <- function(liste, identifiant, nomTable, niveau = 2:3) {
  lapply(liste, function(x) {
    table <- x[[nomTable]]
    if (!length(table)) return(data.frame())

    ids <- lapply(identifiant, function(id) {
      valeur <- x[[id]]
      if (is.null(valeur)) NA else valeur
    })
    names(ids) <- identifiant
    lignes <- list()

    ajouter_ligne <- function(enregistrement) {
      valeurs <- c(
        ids,
        lapply(enregistrement, function(xxx) {
          if (is.null(xxx)) NA else xxx
        })
      )
      lignes[[length(lignes) + 1L]] <<-
        data.frame(valeurs, stringsAsFactors = FALSE, check.names = FALSE)
    }

    # Les objets SIRENE (uniteLegale, adresses) sont des listes nomm\u00e9es
    # repr\u00e9sentant un enregistrement ; les p\u00e9riodes sont des tableaux.
    if (!is.null(names(table)) && any(nzchar(names(table)))) {
      ajouter_ligne(table)
    } else {
      for (xx in table) ajouter_ligne(xx)
    }
    rbind_or_empty(lignes)
  })
}

