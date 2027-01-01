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

test_that("le benchmark calcule les métriques pour les trois moteurs", {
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

  resultat <- benchmark_recherche(corpus, entries = entries, client = client, n = 1L)
  expect_s3_class(resultat, "data.frame")
  expect_equal(nrow(resultat), 3L)
  expect_setequal(resultat$moteur, c("original", "local", "hybride"))
  expect_true(all(resultat$id == "Q1"))
  expect_true(all(resultat$precision5 == 0.2))
  expect_true(all(resultat$rappel5 == 0.5))
  expect_true(all(resultat$premier_rang == 1))
  expect_true(all(resultat$erreur |> is.na()))

  hybride <- resultat[resultat$moteur == "hybride", ]
  expect_equal(hybride$non_resolus, 0.5)
  expect_false(hybride$repli_local)
})

test_that("le benchmark valide le corpus et gère les réponses sans résultat", {
  expect_error(benchmark_recherche(data.frame(id = "Q1")), "Invalid corpus")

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
  expect_true(all(is.na(resultat$utilisables)))
  expect_true(all(is.infinite(resultat$premier_rang)))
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
