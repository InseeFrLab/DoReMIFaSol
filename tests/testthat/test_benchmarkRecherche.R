test_that("la recherche originale valide ses arguments et gère un catalogue vide", {
  expect_error(recherche_catalogue_original(NA_character_), "Invalid query")
  expect_error(recherche_catalogue_original("x", nombre = 0), "Invalid n")
  expect_error(recherche_catalogue_original("x", nombre = 21), "Invalid n")

  resultat <- recherche_catalogue_original("x", entries = list())
  expect_s3_class(resultat, "data.frame")
  expect_equal(nrow(resultat), 0L)
  expect_named(resultat, c(
    "nom", "libelle", "collection", "date_ref", "disponible", "melodi"
  ))
})

test_that("la recherche originale trie, limite et normalise les résultats", {
  entries <- list(
    list(
      nom = "B", libelle = "Beta", collection = "Test",
      date_ref = as.Date("2025-01-01"), disponible = FALSE, melodi = TRUE
    ),
    list(
      nom = "A", libelle = "Été des données", collection = "Test",
      date_ref = as.Date("2024-01-01"), disponible = TRUE, melodi = FALSE,
      label_col = list(NOM = "Cœur")
    )
  )

  resultat <- recherche_catalogue_original("", nombre = 1L, entries = entries)
  expect_equal(resultat$nom, "B")
  expect_equal(resultat$date_ref, "2025-01-01")

  resultat <- recherche_catalogue_original("ete 濤", entries = entries)
  expect_equal(resultat$nom, "A")
  expect_equal(nrow(recherche_catalogue_original("introuvable", entries = entries)), 0L)
  expect_equal(nrow(recherche_catalogue_original("des et les", entries = entries)), 0L)
})

test_that("le benchmark calcule les métriques sur les identifiants uniques", {
  entries <- list(
    list(
      nom = "A", libelle = "Alpha", collection = "Test",
      date_ref = as.Date("2024-01-01"), disponible = TRUE, melodi = FALSE
    )
  )
  client <- new.env(parent = emptyenv())
  client$connect <- function() invisible(NULL)
  client$request <- function(method, params) {
    list(structuredContent = list(results = list(
      list(dataset_id = "INCONNU", dataset_description = list(content = "Inconnu"))
    )))
  }
  corpus <- data.frame(
    id = "Q1", question = "alpha", attendus = "A;B", stringsAsFactors = FALSE
  )

  resultat <- benchmark_recherche(corpus, entries = entries, client = client, n = 5L)
  expect_s3_class(resultat, "data.frame")
  expect_equal(nrow(resultat), 3L)
  expect_setequal(resultat$moteur, c("original", "local", "hybride"))
  expect_true(all(resultat$id == "Q1"))
  expect_equal(
    resultat$precision5,
    unname(c(original = 1, local = 1, hybride = 0.5)[resultat$moteur])
  )
  expect_true(all(resultat$rappel5 == 0.5))
  expect_true(all(resultat$mrr == 1))
  expect_true(all(resultat$premier_rang == 1))
  expect_true(all(resultat$erreur |> is.na()))

  hybride <- resultat[resultat$moteur == "hybride", ]
  expect_equal(hybride$non_resolus, 0.5)
  expect_false(hybride$repli_local)
})

test_that("le benchmark valide le corpus et gère les réponses sans résultat", {
  expect_error(benchmark_recherche(data.frame(id = "Q1")), "Invalid corpus")
  expect_error(benchmark_recherche(data.frame()), "Invalid corpus")

  entries <- list(
    list(nom = "A", libelle = "Alpha", disponible = TRUE)
  )
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    list(structuredContent = list(results = list()))
  }
  corpus <- data.frame(
    id = "Q1", question = "introuvable", attendus = "", stringsAsFactors = FALSE
  )
  resultat <- benchmark_recherche(corpus, entries = entries, client = client)
  expect_equal(nrow(resultat), 3L)
  expect_true(all(resultat$n == 0L))
  expect_true(all(resultat$precision5 == 0))
  expect_true(all(is.na(resultat$rappel5)))
  expect_true(all(is.na(resultat$premier_rang)))
  expect_true(all(resultat$mrr == 0))
  expect_true(all(is.na(resultat$utilisables)))
})

test_that("le benchmark signale un repli local sans masquer une erreur", {
  entries <- list(list(nom = "A", libelle = "Alpha", disponible = TRUE))
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) stop("network unavailable")
  corpus <- data.frame(
    id = "Q1", question = "alpha", attendus = "A", stringsAsFactors = FALSE
  )

  resultat <- benchmark_recherche(corpus, entries = entries, client = client)
  hybride <- resultat[resultat$moteur == "hybride", ]
  expect_true(hybride$repli_local)
  expect_equal(hybride$non_resolus, 0)
  expect_true(is.na(hybride$erreur))
})

test_that("le benchmark déduplique les fichiers avant de calculer @5", {
  resultat <- data.frame(
    nom_court = c("A", "A", "B", "C", "D", "E"),
    disponible_telechargement = TRUE,
    statut_resolution = "resolu"
  )
  metriques <- benchmark_metrics(resultat, "local", attendus = c("A", "E"), n = 5L)
  expect_equal(metriques$n, 5L)
  expect_equal(metriques$precision5, 0.4)
  expect_equal(metriques$rappel5, 1)
  expect_equal(metriques$mrr, 1)

  without_a <- resultat[resultat$nom_court != "A", ]
  metriques <- benchmark_metrics(without_a, "local", attendus = c("A", "E"), n = 5L)
  expect_equal(metriques$rappel5, 0.5)
})

test_that("le benchmark capture une erreur sans interrompre les autres moteurs", {
  entries <- list(list(nom = "A", libelle = "Alpha", disponible = TRUE))
  testthat::local_mocked_bindings(
    recherche_catalogue_original = function(...) stop("original failure"),
    .package = "doremifasol"
  )
  corpus <- data.frame(id = "Q1", question = "alpha", attendus = "A")
  resultat <- benchmark_recherche(corpus, entries = entries)

  original <- resultat[resultat$moteur == "original", ]
  expect_equal(original$n, 0L)
  expect_match(original$erreur, "original failure", fixed = TRUE)
  expect_true(all(resultat$erreur[resultat$moteur != "original"] |> is.na()))
})

test_that("le benchmark privilégie RP_LOGEMENT même quand MCP le classesecond", {
  entries <- fixture_catalogue_hybride()
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    list(structuredContent = list(results = list(
      list(dataset_id = "DS_PRENOM", dataset_description = list(content = "Prénoms")),
      list(dataset_id = "RP_LOGEMENT", dataset_description = list(content = "Logements"))
    )))
  }
  corpus <- data.frame(
    id = "Q27", question = "RP_LOGEMENT", attendus = "RP_LOGEMENT"
  )
  resultat <- benchmark_recherche(corpus, entries = entries, client = client)

  local <- resultat[resultat$moteur == "local", ]
  hybride <- resultat[resultat$moteur == "hybride", ]
  expect_equal(local$premier_rang, 1L)
  expect_equal(local$rappel5, 1)
  expect_equal(hybride$premier_rang, 1L)
  expect_equal(hybride$rappel5, 1)
  expect_equal(hybride$mrr, 1)
})

test_that("la synthèse utilise la MRR sans moyenne de rangs infinis", {
  resultats <- data.frame(
    moteur = c("local", "local"),
    rappel5 = c(1, 0.5),
    precision5 = c(0.2, 0.4),
    mrr = c(1, 0.5),
    temps_secondes = c(1, 3)
  )
  synthese <- benchmark_synthese(resultats)
  expect_equal(synthese$mrr, 0.75)
  expect_equal(synthese$rappel5, 0.75)
  expect_equal(synthese$temps_secondes, 2)
})
