#' Télécharger un fichier sur le site de l'Insee
#'
#' @param donnees le nom court des données que l'on souhaite télécharger sur le site de l'Insee. La description complète des données associés à ce nom figure dans la table [`liste_donnees`]. Insensible à la casse.
#' @param date optionnel : le millésime des données si nécessaire. Peut prendre le format YYYY ou encore DD/MM/YYYY ; dans le dernier cas, on prendra le premier jour de la période de référence. Spécifier `"dernier"` sélectionne automatiquement le millésime le plus récent.
#' @param telDir optionnel : le dossier dans lequel sont téléchargées les données brutes. Par défaut, la valeur définie par `options(doremifasol.telDir = ...)`. Si l'utilisateur n'a pas défini cette valeur au préalable, un dossier temporaire de cache.
#' @param argsApi optionnel : dans le cas où c'est une API REST qui est utilisée, il est possible de spécifier des paramètres spécifiques à cette API de manière à collecter l'information désirée. Cf. section _Details_.
#' @param force forcer le téléchargement, même si le fichier a déjà été téléchargé (et est identique). 
#' 
#' @details 
#' La fonction permet de télécharger les données disponibles sur le site de l'Insee sous format csv, xls ou encore xlsx. Elle permet également, de manière expérimentale, de requêter certaines API REST de l'Insee ; ces services peuvent être repérés dans la table [`liste_donnees`] grâce à la variable `api_rest`.
#'
#' @return Une liste contenant le résultat du téléchargement et les informations pour l'importation des données en R (de manière invisible).
#' @export
#'
#' @examples \dontrun{
#' telechargerFichier(donnees = "BPE_ENS")
#' 
#' telechargerFichier("RP_LOGEMENT", date = "2016")
#' }
#' @importFrom utils unzip tail
#' @export
telechargerFichier <- function(donnees, date=NULL, telDir=getOption("doremifasol.telDir"), argsApi=NULL, force=FALSE) {
  
  ## vérifie donnees et date. si ok les infos nécessaires sont extraites dans caract
  caract <- infosDonnees(donnees, date)
  
  ## test de la connexion
  if (!curl::has_internet()) stop("aucune connexion Internet")
  
  #dossier de téléchargement # si NULL aller dans le cache
  cache <- FALSE
  if (is.null(telDir)) {
    telDir <- tempdir()
    cache <- TRUE
  } else {
    if (!dir.exists(telDir) && !dir.create(telDir, recursive = TRUE)) {
      stop("Impossible de cr\u00e9er le r\u00e9pertoire de t\u00e9l\u00e9chargement : ", telDir)
    }
  }

  api_error <- NULL

  ## télécharge les fichiers csv, xls, xlsx...
  if (!caract$api_rest) {
    if (!caract$disponible)
      stop("Fichier non disponible au t\u00e9l\u00e9chargement.")
    
    if (caract$zip){
      if (grepl(".*\\.zip", basename(caract$lien))){
        nomFichier <- file.path(telDir, basename(caract$lien))
      } else {
        nomFichier <- file.path(telDir, paste0(caract$nom, ".zip"))
      }
    } else {
      if (grepl(paste0(".*\\.", caract$type), basename(caract$lien))){
        nomFichier <- file.path(telDir, basename(caract$lien))
      } else {
        nomFichier <- file.path(telDir, paste0(caract$nom, ".", caract$type))
      }
    }
    dl <- NULL
    
    if (!file.exists(nomFichier) || force) {
      telechargement <- telecharger_fichier_http(caract$lien, nomFichier)
      if (is.null(telechargement$result)) return(telechargement)
      dl <- 0
      if (tools::md5sum(nomFichier) != caract$md5) {
        warning("Fichier sur insee.fr modifi\u00e9 ou corruption lors du t\u00e9l\u00e9chargement.")
      }
      if (cache)
        message("Aucun r\u00e9pertoire d'importation n'est d\u00e9fini. Les donn\u00e9es ont \u00e9t\u00e9 t\u00e9l\u00e9charg\u00e9es par d\u00e9faut dans le dossier: ", telDir)
    } else if (tools::md5sum(nomFichier) != caract$md5){
      if (cache) {
        message("Aucun r\u00e9pertoire d'importation n'est d\u00e9fini. Les donn\u00e9es utilis\u00e9es sont stock\u00e9es dans le dossier: ", telDir)}
      message("Les donn\u00e9es doivent \u00eatre mises \u00e0 jour.")
      telechargement <- telecharger_fichier_http(caract$lien, nomFichier)
      if (is.null(telechargement$result)) return(telechargement)
      dl <- 0
    } else {
      dl <- 0
      message("Donn\u00e9es d\u00e9j\u00e0 pr\u00e9sentes dans ", shQuote(telDir), ", pas de nouveau t\u00e9l\u00e9chargement.")
    }
    
    if (caract$zip) {
      fileArchive <- nomFichier
      fichierAImporter <- paste0(telDir, "/", caract$fichier_donnees)
    } else {
      fileArchive <- NULL
      fichierAImporter <- nomFichier
    }
    
    if (caract$type == "csv") {
      argsImport <- list(file = fichierAImporter, delim = eval(parse(text = caract$separateur)), col_names = TRUE)
      if (!is.null(caract$encoding))
        argsImport[["locale"]] <- readr::locale(encoding = caract$encoding)
      if (!is.null(caract$valeurs_manquantes))
        argsImport[["na"]] <- unlist(strsplit(caract$valeurs_manquantes, "/"))
    } else if (caract$type == "xls") {
      argsImport <- list(path = fichierAImporter, skip = caract$premiere_ligne - 1, sheet = caract$onglet)
      if (!is.null(caract$derniere_ligne))
        argsImport[["n_max"]] <- caract$derniere_ligne - caract$premiere_ligne
      if (!is.null(caract$valeurs_manquantes))
        argsImport[["na"]] <- unlist(strsplit(caract$valeurs_manquantes, "/"))
    } else if (caract$type == "xlsx") {
      argsImport <- list(path = fichierAImporter, sheet = caract$onglet, skip = caract$premiere_ligne - 1)
    } else if (caract$type == "parquet") {
      argsImport <- list(file = fichierAImporter)
    }
    
    if (!is.null(caract$type_col)) {
      listvar <- lapply(
        caract$type_col,
        function(x) eval(parse(text = paste0("readr::col_", x, "()")))
      )
      cols <- readr::cols()
      cols$cols <- listvar
      argsImport[["col_types"]] <- cols
    }
    
  } else {
    
    ## télécharge les données sur l'API
    
    if (!nzchar(Sys.getenv("INSEE_API_TOKEN")))
      stop("d\u00e9finir la variable d'environnement INSEE_API_TOKEN : voir https://github.com/InseeFrLab/DoReMIFaSol/tree/new-api#requ%C3%AAter-une-api-rest--le-r%C3%A9pertoire-dentreprises-sirene")
    token <- Sys.getenv("INSEE_API_TOKEN")
    
    timestamp <- format(Sys.time(), "%Y%m%d%H%M%S")
    dossier_json <- file.path(
      telDir,
      paste0("json_API_", caract$nom, "_", timestamp, "_", genererSuffixe(4))
    )
    if (!dir.create(dossier_json, recursive = TRUE)) {
      stop("Impossible de cr\u00e9er le r\u00e9pertoire JSON : ", dossier_json)
    }
    writeLines(
      utils::URLdecode(httr2::url_modify(caract$lien, query = argsApi)),
      file.path(dossier_json, "requete.txt")
    )
    
    if (!is.null(date))
      argsApi <- c(date = as.character(date), argsApi)
    if (is.null(argsApi$nombre)) {
      argsApi[["nombre"]] <- 0
      url <- httr2::url_modify(caract$lien, query = argsApi)
      res <- tryCatch(
        httr2::req_perform(request_api_sirene(url, token)),
        error = function(e) stop("\u00c9chec de la requ\u00eate API : ", e$message)
      )
      statut <- if (is.null(res)) 429 else httr2::resp_status(res)
      if (statut != 200 && statut != 404) {
        return(list(result = NULL, message = statut))
      }
      total <- if (statut == 404) {
        0
      } else {
        tryCatch(httr2::resp_body_json(res)$header$total, error = function(e) NULL)
      }
    } else {
      total <- argsApi[["nombre"]]
    }
    total <- valider_total_api(total)
    argsApi[["nombre"]] <- min(total, 1000)
    if (total > 1000)
      argsApi[["curseur"]] <- "*"
    nombrePages <- ceiling(total/1000)
    url <- httr2::url_modify(caract$lien, query = argsApi)
    fichierAImporter <- sprintf("%s/results_%06i.json", dossier_json, 1)
    res <- requeteApiSirene(url = url, fichier = fichierAImporter, token = token)
    statut <- if (is.null(res)) 429 else httr2::resp_status(res)
    resultat <- statut
    if (statut != 200) {
      api_error <- statut
    } else if (nombrePages > 1) {
      for (k in 2:nombrePages) {
        corps <- tryCatch(httr2::resp_body_json(res), error = function(e) NULL)
        curseur <- corps$header$curseurSuivant
        if (length(curseur) != 1 || is.na(curseur) ||
            !nzchar(as.character(curseur))) {
          api_error <- "R\u00e9ponse API sans curseur suivant."
          break
        }
        argsApi[["curseur"]] <- curseur
        url <- httr2::url_modify(caract$lien, query = argsApi)
        fichier_page <- sprintf("%s/results_%06i.json", dossier_json, k)
        fichierAImporter <- c(fichierAImporter, fichier_page)
        res <- requeteApiSirene(url, fichier_page, token)
        statut <- if (is.null(res)) 429 else httr2::resp_status(res)
        resultat <- c(resultat, statut)
        if (statut != 200) {
          api_error <- statut
          break
        }
      }
    }
    dl <- NULL
    if (is.null(api_error) && all(resultat == 200)) dl <- 0
    argsImport <- list(fichier = fichierAImporter, nom = caract$nom)
    fileArchive <- NULL
    
  }
  
  invisible(
    list(
      result      = dl,
      message     = api_error,
      lien        = caract$lien,
      zip         = caract$zip,
      big_zip     = caract$big_zip,
      fileArchive = fileArchive,
      type        = caract$type,
      argsImport  = argsImport,
      collection  = caract$collection,
      nom         = caract$nom
    )
  )
  
}

telecharger_fichier_http <- function(url, destination) {
  temporaire <- tempfile(
    pattern = ".telechargement-",
    tmpdir = dirname(destination)
  )
  on.exit(unlink(temporaire), add = TRUE)

  res <- tryCatch(
    httr2::req_perform(request_fichier(url), path = temporaire),
    error = function(e) {
      stop("\u00c9chec du t\u00e9l\u00e9chargement : ", e$message, call. = FALSE)
    }
  )
  statut <- httr2::resp_status(res)
  if (statut != 200) return(list(result = NULL, message = statut))
  if (!file.exists(temporaire)) {
    writeBin(httr2::resp_body_raw(res), temporaire)
  }

  # Ne pas detruire un cache valide si le nouveau fichier ne peut pas etre
  # ecrit. Le fichier temporaire est sur le meme disque que la destination.
  if (file.exists(destination)) {
    if (!file.copy(temporaire, destination, overwrite = TRUE)) {
      stop("Impossible de remplacer le fichier telecharge : ", destination,
           call. = FALSE)
    }
  } else if (!file.rename(temporaire, destination)) {
    if (!file.copy(temporaire, destination, overwrite = TRUE)) {
      stop("Impossible d'enregistrer le fichier telecharge : ", destination,
           call. = FALSE)
    }
  }
  list(result = 0, message = NULL)
}

valider_total_api <- function(total) {
  total <- tryCatch(suppressWarnings(as.numeric(total)), error = function(e) NA_real_)
  if (length(total) != 1 || !is.finite(total) || total < 0 || total != floor(total)) {
    stop("Le nombre de r\u00e9sultats API est invalide.", call. = FALSE)
  }
  total
}

genererSuffixe <- function(longueur) {
  liste <- c(0:9, letters, LETTERS)
  paste(sample(liste, longueur, replace = TRUE), collapse = "")
}

request_fichier <- function(url) {
  req <- httr2::request(url)
  req <- httr2::req_progress(req)
  req <- httr2::req_timeout(req, 300)
  httr2::req_error(req, is_error = function(resp) FALSE)
}

request_api_sirene <- function(
    url, token,
    nbTentatives = getOption("doremifasol.api_retries", 5)) {
  req <- httr2::request(url)
  req <- httr2::req_headers(
    req,
    accept = "application/json;charset=utf-8;qs=1",
    `X-INSEE-Api-Key-Integration` = token
  )
  req <- httr2::req_progress(req)
  req <- httr2::req_timeout(req, 60)
  req <- httr2::req_retry(
    req,
    max_tries = nbTentatives,
    max_seconds = getOption("doremifasol.api_retry_seconds", 300),
    retry_on_failure = TRUE,
    is_transient = function(resp) {
      statut <- httr2::resp_status(resp)
      statut == 429 || statut >= 500
    }
  )
  httr2::req_error(req, is_error = function(resp) FALSE)
}

requeteApiSirene <- function(
    url, fichier, token,
    nbTentatives = getOption("doremifasol.api_retries", 5)) {
  req <- request_api_sirene(url, token, nbTentatives)
  tryCatch(
    httr2::req_perform(req, path = fichier),
    error = function(e) {
      message(e$message)
      NULL
    }
  )
}
