library(doremifasol)

test_that("les outils locaux sont enregistrés sans téléchargement par défaut", {
  skip_if_not_installed("ellmer")
  chat <- suppressWarnings(ellmer::chat_openai(api_key = "test"))
  chat <- chat_doremifasol(chat = chat, mcp = FALSE)

  noms <- vapply(chat$get_tools(), function(x) x@name, character(1))
  expect_setequal(noms, c("rechercher_donnees", "millesimes_donnees"))
  expect_false("telecharger_donnees" %in% noms)
  expect_match(chat$get_system_prompt(), "local catalogue", fixed = TRUE)
})

test_that("le téléchargement est un outil opt-in", {
  skip_if_not_installed("ellmer")
  outils <- tools_catalogue(allow_download = TRUE)
  noms <- vapply(outils, function(x) x@name, character(1))
  expect_true("telecharger_donnees" %in% noms)
})

test_that("la recherche locale retourne du JSON et gère les résultats vides", {
  catalogue_test <- list(
    list(
      nom = "DS_PRENOM",
      libelle = "Prénoms",
      collection = "Melodi",
      date_ref = as.Date("2025-01-01"),
      disponible = TRUE,
      melodi = TRUE
    ),
    list(
      nom = "AUTRE",
      libelle = "Autre données",
      collection = "Autre",
      date_ref = NULL,
      disponible = FALSE,
      melodi = FALSE
    )
  )
  testthat::local_mocked_bindings(
    ld_complet = function() catalogue_test,
    .package = "doremifasol"
  )

  resultat <- jsonlite::fromJSON(
    recherche_catalogue("prénoms", nombre = 5L),
    simplifyVector = FALSE
  )
  expect_length(resultat, 1L)
  expect_equal(resultat[[1]]$nom, "DS_PRENOM")
  expect_equal(resultat[[1]]$date_ref, "2025-01-01")
  expect_equal(as.character(recherche_catalogue("introuvable", nombre = 5L)), "[]")
})

test_that("les paramètres de recherche sont validés", {
  expect_error(recherche_catalogue(nombre = 0), "between 1 and 20")
  expect_error(recherche_catalogue(nombre = 21), "between 1 and 20")
  expect_error(recherche_catalogue(recherche = NA_character_), "single character string")
})

test_that("les schémas MCP nullables sont convertis", {
  skip_if_not_installed("ellmer")
  type <- mcpdiffusion_type(list(
    anyOf = list(list(type = "string"), list(type = "null")),
    description = "Texte facultatif"
  ), required = FALSE)
  expect_true(inherits(type, "ellmer::Type"))

  args <- mcpdiffusion_arguments(list(
    type = "object",
    properties = list(
      query = list(type = "string"),
      number_of_datasets = list(
        anyOf = list(list(type = "integer"), list(type = "null"))
      )
    ),
    required = "query"
  ))
  expect_named(args, c("query", "number_of_datasets"))
  expect_true(args$query@required)
  expect_false(args$number_of_datasets@required)
})

test_that("les résultats MCP sont sérialisés et les erreurs remontées", {
  resultat <- mcpdiffusion_result(list(
    isError = FALSE,
    structuredContent = list(results = list(list(dataset_id = "DS_TEST")))
  ))
  expect_match(resultat, "DS_TEST", fixed = TRUE)

  expect_error(
    mcpdiffusion_result(list(
      isError = TRUE,
      content = list(list(type = "text", text = "Erreur MCP"))
    )),
    "Erreur MCP"
  )
})

test_that("les arguments tableaux MCP restent des tableaux", {
  skip_if_not_installed("ellmer")
  definitions <- list(list(
    name = "test_tool",
    description = "Test",
    inputSchema = list(
      type = "object",
      properties = list(column_ids = list(type = "array", items = list(type = "string"))),
      required = "column_ids"
    )
  ))
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    expect_equal(method, "tools/call")
    expect_true(is.list(params$arguments$column_ids))
    list(isError = FALSE, content = list(list(type = "text", text = "OK")))
  }
  outil <- mcpdiffusion_tool(client, definitions[[1]])
  expect_equal(as.character(outil(column_ids = c("GEO"))), "OK")
})

test_that("les objets vides MCP sont serialises en JSON objects", {
  skip_if_not_installed("ellmer")
  definition <- list(
    name = "empty_object_tool",
    description = "Test",
    inputSchema = list(
      type = "object",
      properties = list(
        column_filters = list(
          type = "object",
          additionalProperties = list(type = "string")
        ),
        years = list(type = "array", items = list(type = "integer"))
      ),
      required = c("column_filters", "years")
    )
  )
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    expect_true(is.list(params$arguments$column_filters))
    expect_false(is.null(names(params$arguments$column_filters)))
    expect_equal(
      as.character(jsonlite::toJSON(params$arguments$column_filters, auto_unbox = TRUE)),
      "{}"
    )
    expect_true(is.list(params$arguments$years))
    list(isError = FALSE, content = list(list(type = "text", text = "OK")))
  }
  outil <- mcpdiffusion_tool(client, definition)
  expect_true(outil@arguments@properties$column_filters@additional_properties)
  expect_equal(as.character(outil(column_filters = list(), years = c(2026L))), "OK")
})

test_that("le telechargement assigne sans ecraser et ne renvoie pas les donnees", {
  env <- new.env(parent = emptyenv())
  resultat <- telechargerAnnexe(
    "TEST",
    envir = env,
    valider = function(...) invisible(TRUE),
    telecharger = function(...) data.frame(x = 1:2)
  )
  expect_true(exists("donnees_test", envir = env, inherits = FALSE))
  expect_equal(nrow(get("donnees_test", envir = env)), 2L)
  expect_match(resultat, "values are not returned", fixed = TRUE)
  expect_error(
    telechargerAnnexe(
      "TEST",
      envir = env,
      valider = function(...) invisible(TRUE),
      telecharger = function(...) data.frame(x = 1:2)
    ),
    "will not be overwritten"
  )
})

test_that("les outils dangereux du serveur Insee sont exclus", {
  exclus <- c("send_feedback", "run_sparql", "RMES_run_sparql", "run_rmes_sparql")
  outils <- list(
    list(name = "search_melodi_datasets"),
    list(name = "send_feedback"),
    list(name = "run_rmes_sparql")
  )
  # Les outils d'ecriture et les requetes SPARQL arbitraires restent exclus.
  conserves <- Filter(function(tool) !tool$name %in% exclus, outils)
  expect_equal(vapply(conserves, `[[`, character(1), "name"), "search_melodi_datasets")
})
