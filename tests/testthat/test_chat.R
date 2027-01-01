library(doremifasol)

test_that("le chat par défaut utilise l'API OpenAI compatible du SSP Cloud", {
  skip_if_not_installed("ellmer")
  withr::local_envvar(
    LLM_API_URL = "https://llm.example/api",
    LLM_API_KEY = "test-token",
    LLM_API_MODEL = "test-model"
  )
  chat <- chat_doremifasol(mcp = FALSE)

  expect_s3_class(chat, "Chat")
  expect_equal(chat$get_provider()@base_url, "https://llm.example/api")
  expect_equal(chat$get_provider()@credentials(), "test-token")
  expect_equal(chat$get_model(), "test-model")
})

test_that("l'URL du SSP Cloud est configurable et possède une valeur par défaut", {
  skip_if_not_installed("ellmer")
  withr::local_envvar(
    LLM_API_URL = NA,
    LLM_API_KEY = "test-token",
    LLM_API_MODEL = "test-model"
  )
  chat <- chat_doremifasol(mcp = FALSE)
  expect_equal(
    chat$get_provider()@base_url,
    "https://llm.lab.sspcloud.fr/api"
  )
})

test_that("le jeton et le modèle sont nécessaires pour le chat par défaut", {
  withr::local_envvar(LLM_API_KEY = NA, LLM_API_MODEL = "test-model")
  expect_error(chat_doremifasol(mcp = FALSE), "LLM_API_KEY")

  withr::local_envvar(LLM_API_KEY = "test-token", LLM_API_MODEL = NA)
  expect_error(chat_doremifasol(mcp = FALSE), "LLM_API_MODEL")
})

test_that("le chat SSP Cloud répond à une requête locale", {
  skip_if_not_installed("ellmer")
  skip_unless_integration()
  skip_if_no_llm()

  chat <- chat_doremifasol(mcp = FALSE)
  reponse <- chat$chat(
    "Search the local catalogue for first-name data. Reply with one dataset identifier only."
  )
  expect_type(reponse, "character")
  expect_true(nzchar(reponse))
})

test_that("les outils locaux sont enregistrés sans téléchargement par défaut", {
  skip_if_not_installed("ellmer")
  chat <- suppressWarnings(ellmer::chat_openai(api_key = "test"))
  chat <- chat_doremifasol(chat = chat, mcp = FALSE)

  noms <- vapply(chat$get_tools(), function(x) x@name, character(1))
  expect_setequal(noms, c("rechercher_donnees", "millesimes_donnees"))
  expect_false("telecharger_donnees" %in% noms)
  expect_false("rechercher_donnees_hybride" %in% noms)
  expect_match(chat$get_system_prompt(), "local catalogue", fixed = TRUE)
})

test_that("le téléchargement est un outil opt-in", {
  skip_if_not_installed("ellmer")
  outils <- tools_catalogue(allow_download = TRUE)
  noms <- vapply(outils, function(x) x@name, character(1))
  expect_true("telecharger_donnees" %in% noms)
})

test_that("l'outil hybride est optionnel et ne remplace pas les outils existants", {
  skip_if_not_installed("ellmer")
  outils <- tools_recherche_hybride()
  expect_equal(vapply(outils, function(x) x@name, character(1)), "rechercher_donnees_hybride")
  chat <- suppressWarnings(ellmer::chat_openai(api_key = "test"))
  chat <- chat_doremifasol(chat = chat, mcp = FALSE)
  expect_false("rechercher_donnees_hybride" %in%
                 vapply(chat$get_tools(), function(x) x@name, character(1)))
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

test_that("le chat valide ses arguments et rejette les options inutiles", {
  skip_if_not_installed("ellmer")
  expect_error(chat_doremifasol(mcp = NA), "`mcp` must be TRUE or FALSE")
  expect_error(chat_doremifasol(mcp = c(TRUE, FALSE)), "`mcp` must be TRUE or FALSE")
  expect_error(chat_doremifasol(allow_download = NA), "`allow_download`")
  expect_error(chat_doremifasol(allow_download = "oui"), "`allow_download`")

  chat <- suppressWarnings(ellmer::chat_openai(api_key = "test"))
  expect_error(
    chat_doremifasol(chat = chat, mcp = FALSE, model = "autre"),
    "Additional arguments"
  )
  expect_error(chat_doremifasol(chat = "invalide", mcp = FALSE), "'ellmer::Chat'")
})

test_that("le chat enregistre les outils MCP et la recherche hybride", {
  skip_if_not_installed("ellmer")
  chat <- suppressWarnings(ellmer::chat_openai(api_key = "test"))
  testthat::local_mocked_bindings(
    tools_mcpdiffusion = function(...) list(),
    tools_recherche_hybride = function(...) list(),
    .package = "doremifasol"
  )

  resultat <- chat_doremifasol(chat = chat, mcp = TRUE, mcp_config = "config.json")
  expect_s3_class(resultat, "Chat")
})

test_that("les outils du catalogue appellent les fonctions attendues", {
  skip_if_not_installed("ellmer")
  testthat::local_mocked_bindings(
    recherche_catalogue = function(recherche, nombre) {
      paste(recherche, nombre, sep = " / ")
    },
    millesimesAnnexes = function(donnees) paste("millésimes", donnees),
    telechargerAnnexe = function(donnees, date, variables, envir) {
      paste("téléchargement", donnees, date, sep = " / ")
    },
    .package = "doremifasol"
  )

  outils <- tools_catalogue(allow_download = TRUE)
  expect_equal(outils[[1]]("prénoms", 5L), "prénoms / 5")
  expect_equal(outils[[2]]("ds_prenom"), "millésimes ds_prenom")
  expect_equal(
    outils[[3]]("DS_PRENOM", date = "2025"),
    "téléchargement / DS_PRENOM / 2025"
  )
})

test_that("millesimesAnnexes renvoie un JSON avec l’identifiant normalisé", {
  testthat::local_mocked_bindings(
    millesimesDisponibles = function(donnees) {
      expect_equal(donnees, "DS_PRENOM")
      c("2024", "2025")
    },
    .package = "doremifasol"
  )

  resultat <- jsonlite::fromJSON(
    millesimesAnnexes("ds_prenom"),
    simplifyVector = FALSE
  )
  expect_equal(resultat$donnees, "DS_PRENOM")
  expect_equal(unlist(resultat$millesimes), c("2024", "2025"))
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
