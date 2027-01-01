# Script de benchmark reproductible ; exécuter avec Rscript depuis la racine.
pkgload::load_all(".", quiet = TRUE)
corpus <- read.csv("tests/testthat/fixtures/corpus-recherche.csv", stringsAsFactors = FALSE)
client <- mcpdiffusion_client()
invisible(client$connect())
dir.create("benchmark", showWarnings = FALSE)
resultats <- list()
for (i in seq_len(nrow(corpus))) {
  for (moteur in c("original", "local", "hybride")) {
    question <- corpus$question[[i]]
    attendus <- toupper(strsplit(corpus$attendus[[i]] %||% "", ";", fixed = TRUE)[[1]])
    attendus <- attendus[nzchar(attendus)]
    debut <- proc.time()[["elapsed"]]
    erreur <- NA_character_
    resultat <- tryCatch({
      if (moteur == "original") {
        x <- recherche_catalogue_original(question, 5L, ld_complet())
        noms <- x$nom
        usable <- x$disponible
      } else if (moteur == "local") {
        x <- rechercherDonnees(question, n = 5L, moteur = "local", entries = ld_complet())
        noms <- x$nom_court
        usable <- x$disponible_telechargement
      } else {
        x <- rechercherDonnees(question, n = 5L, moteur = "hybride", entries = ld_complet(), client = client)
        noms <- x$nom_court
        usable <- x$disponible_telechargement
      }
      x
    }, error = function(e) {
      erreur <<- conditionMessage(e)
      NULL
    })
    temps <- proc.time()[["elapsed"]] - debut
    if (is.null(resultat)) {
      noms <- character()
      usable <- logical()
    }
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
    resultats[[length(resultats) + 1L]] <- data.frame(
      id = corpus$id[[i]], question = question, moteur = moteur,
      n = length(noms),
      precision5 = if (length(noms)) sum(pertinent) / 5 else 0,
      rappel5 = if (length(attendus)) sum(pertinent) / length(attendus) else NA_real_,
      premier_rang = if (is.na(premier)) Inf else premier,
      utilisables = if (length(noms)) mean(!is.na(usable) & usable) else NA_real_,
      non_resolus = if (length(noms) && "statut_resolution" %in% names(resultat)) {
        sum(resultat$statut_resolution == "non_resolu", na.rm = TRUE) / length(noms)
      } else NA_real_,
      repli_local = if (length(noms) && "diagnostic" %in% names(resultat) &&
                        any(grepl("repli local", resultat$diagnostic, fixed = TRUE))) TRUE else FALSE,
      temps_secondes = temps, erreur = erreur,
      stringsAsFactors = FALSE
    )
    saveRDS(do.call(rbind, resultats), "benchmark/resultats-partiel.rds")
    write.csv(do.call(rbind, resultats), "benchmark/resultats-partiel.csv", row.names = FALSE)
    cat(i, corpus$id[[i]], moteur, "rows=", length(noms), "seconds=", round(temps, 3), "error=", erreur, "\n")
  }
}
resultats <- do.call(rbind, resultats)
saveRDS(resultats, "benchmark/resultats.rds")
write.csv(resultats, "benchmark/resultats.csv", row.names = FALSE)
cat("Benchmark terminé :", nrow(resultats), "lignes\n")
evaluees <- resultats[!is.na(resultats$rappel5), , drop = FALSE]
cat("Benchmark terminé :", nrow(resultats), "lignes ;", length(unique(evaluees$id)), "requêtes évaluées\n")
print(aggregate(cbind(precision5, rappel5, temps_secondes) ~ moteur, evaluees, function(x) mean(x, na.rm = TRUE)))
