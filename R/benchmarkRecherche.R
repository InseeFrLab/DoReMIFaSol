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

#' @noRd
benchmark_recherche <- function(corpus,entries = ld_complet(),client = NULL,n = 5L) {
  if (!is.data.frame(corpus) || !all(c("id","question","attendus") %in% names(corpus))) stop("Invalid corpus")
  resultats <- list()
  if (!is.null(client) && is.function(client$connect)) client$connect()
  for (i in seq_len(nrow(corpus))) {
    question <- corpus$question[[i]]
    attendus <- toupper(strsplit(corpus$attendus[[i]] %||% "", ";", fixed=TRUE)[[1]])
    attendus <- attendus[nzchar(attendus)]
    for (moteur in c("original","local","hybride")) {
      debut <- proc.time()[["elapsed"]]
      erreur <- NULL
      if (moteur == "original") {
        resultat <- recherche_catalogue_original(question,n,entries)
        noms <- resultat$nom
        usable <- resultat$disponible
      } else if (moteur == "local") {
        resultat <- rechercherDonnees(question,n=n,moteur="local",entries=entries)
        noms <- resultat$nom_court
        usable <- resultat$disponible_telechargement
      } else {
        if (is.null(client)) {
          resultat <- rechercherDonnees(question,n=n,moteur="hybride",entries=entries)
        } else {
          resultat <- rechercherDonnees(question,n=n,moteur="hybride",entries=entries,client=client)
        }
        noms <- resultat$nom_court
        usable <- resultat$disponible_telechargement
      }
      temps <- proc.time()[["elapsed"]]-debut
      resultat <- utils::head(resultat, 5L)
      if (moteur == "original") {
        noms <- resultat$nom
        usable <- resultat$disponible
      } else {
        noms <- resultat$nom_court
        usable <- resultat$disponible_telechargement
      }
      pertinent <- toupper(noms) %in% attendus
      premier <- which(pertinent)[1]
      resultats[[length(resultats)+1L]] <- data.frame(
        id=corpus$id[[i]],question=question,moteur=moteur,n=length(noms),
        precision5=if(length(noms))sum(pertinent)/5 else 0,
        rappel5=if(length(attendus))sum(pertinent)/length(attendus) else NA_real_,
        premier_rang=if(is.na(premier))Inf else premier,
        utilisables=if(length(noms))mean(!is.na(usable) & usable) else NA_real_,
        non_resolus=if(length(noms) && "statut_resolution" %in% names(resultat))sum(resultat$statut_resolution=="non_resolu",na.rm=TRUE)/length(noms) else NA_real_,
        repli_local=if(length(noms) && "diagnostic" %in% names(resultat))any(grepl("repli local", resultat$diagnostic, fixed=TRUE)) else FALSE,
        temps_secondes=temps,erreur=if(is.null(erreur))NA_character_ else erreur,
        stringsAsFactors=FALSE
      )
    }
  }
  do.call(rbind,resultats)
}
