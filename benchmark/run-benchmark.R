# Script de benchmark reproductible ; exécuter avec Rscript depuis la racine.
pkgload::load_all(".", quiet = TRUE)
corpus <- read.csv(
  "tests/testthat/fixtures/corpus-recherche.csv",
  stringsAsFactors = FALSE
)
entries <- ld_complet()
client <- mcpdiffusion_client()
dir.create("benchmark", showWarnings = FALSE)

resultats <- benchmark_recherche(corpus, entries = entries, client = client)
saveRDS(resultats, "benchmark/resultats.rds")
write.csv(resultats, "benchmark/resultats.csv", row.names = FALSE)
synthese <- benchmark_synthese(resultats)
print(synthese, row.names = FALSE)
cat(
  "Benchmark terminé :", nrow(resultats), "lignes ;",
  sum(!is.na(resultats$rappel5) & !duplicated(resultats$id)),
  "requêtes évaluées\n"
)
print(resultats[resultats$id %in% c("Q27", "Q28"), ], row.names = FALSE)
