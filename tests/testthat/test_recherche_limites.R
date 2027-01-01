test_that("la recherche valide les entrées sans appeler MCP", {
  client <- new.env(parent = emptyenv())
  client$request <- function(...) stop("MCP must not be called")
  entries <- fixture_catalogue_hybride()

  expect_error(rechercherDonnees("", entries = entries, client = client), "nonempty")
  expect_error(rechercherDonnees(NA_character_, entries = entries, client = client), "nonempty")
  expect_error(rechercherDonnees(1, entries = entries, client = client), "nonempty")
  expect_error(rechercherDonnees("x", n = 0, entries = entries, client = client), "between 1 and 20")
  expect_error(rechercherDonnees("x", n = 1.5, entries = entries, client = client), "between 1 and 20")
  expect_error(rechercherDonnees("x", entries = entries, client = client, unknown = TRUE), "Unknown arguments")
})

test_that("les réponses MCP mal formées sont rejetées explicitement", {
  entries <- fixture_catalogue_hybride()
  client <- new.env(parent = emptyenv())
  client$request <- function(...) list(structuredContent = list())
  expect_error(
    rechercherDonnees("x", moteur = "mcp", entries = entries, client = client),
    "missing results"
  )

  client$request <- function(...) list(structuredContent = list(results = list(list())))
  expect_error(
    rechercherDonnees("x", moteur = "mcp", entries = entries, client = client),
    "invalid dataset_id"
  )

  client$request <- function(...) stop("not a list")
  expect_error(mcpdiffusion_parse_result(1), "Malformed MCP response")
  expect_error(mcpdiffusion_parse_result(character()), "no content")
  expect_error(mcpdiffusion_parse_result("not json"), "Malformed MCP JSON")
  expect_error(mcpdiffusion_parse_result(list(content = list())), "no content")
})

test_that("la fusion RRF gère les résultats absents et les rangs manquants", {
  vide <- schema_recherche()
  expect_equal(nrow(fusionner_rrf(vide, vide)), 0L)

  local <- ligne_vide_recherche()
  local$nom_court <- "A"
  local$rang_local <- NA_integer_
  local$score_local <- 0
  mcp <- ligne_vide_recherche()
  mcp$nom_court <- "B"
  mcp$identifiant_mcp <- "B"
  mcp$rang_mcp <- NA_integer_
  expect_warning(
    resultat <- fusionner_rrf(local, mcp),
    "no non-missing arguments"
  )
  expect_equal(nrow(resultat), 2L)
  expect_true(all(resultat$score_rrf == 0))
})

test_that("la génération de code refuse les entrées invalides", {
  ligne <- data.frame(
    nom_court = "A", disponible_telechargement = TRUE,
    api_rest = FALSE, date_ref_suspecte = FALSE
  )
  valider <- function(...) list(nom = "A", api_rest = FALSE, date_ref = as.Date("2024-01-01"))

  expect_true(is.na(generer_code_telechargement(ligne[0, , drop = FALSE], valider = valider)))
  expect_true(is.na(generer_code_telechargement(ligne[, "nom_court", drop = FALSE], valider = valider)))
  expect_true(is.na(generer_code_telechargement(
    transform(ligne, disponible_telechargement = FALSE), valider = valider
  )))
  expect_true(is.na(generer_code_telechargement(ligne, date = NA, valider = valider)))
  expect_true(is.na(generer_code_telechargement(ligne, vars = "", valider = valider)))
  expect_true(is.na(generer_code_telechargement(ligne, argsApi = list(x = NA), valider = valider)))
  expect_true(is.na(generer_code_telechargement(
    ligne, valider = function(...) stop("invalid")
  )))
  expect_true(is.na(generer_code_telechargement(
    ligne, valider = function(...) list(disponible = FALSE)
  )))
})

test_that("le parsing MCP accepte le JSON texte et les erreurs de contenu", {
  expect_equal(
    mcpdiffusion_parse_result('{"results":[{"dataset_id":"A"}]}')$results[[1]]$dataset_id,
    "A"
  )
  expect_error(
    mcpdiffusion_parse_result(list(isError = TRUE, content = list(
      list(type = "text", text = "erreur"), list(type = "image")
    ))),
    "erreur"
  )
  expect_equal(
    mcpdiffusion_parse_result(list(structuredContent = list(results = list()))),
    list(results = list())
  )
})

test_that("les outils du chat formatent les résultats et valident leurs entrées", {
  skip_if_not_installed("ellmer")
  testthat::local_mocked_bindings(
    rechercherDonnees = function(...) data.frame(),
    .package = "doremifasol"
  )
  outil <- tools_recherche_hybride()[[1]]
  expect_equal(as.character(outil("x")), "Aucun resultat de recherche.")

  testthat::local_mocked_bindings(
    rechercherDonnees = function(...) data.frame(
      nom_court = "A", libelle = NA_character_,
      disponible_telechargement = TRUE, code_r = NA_character_,
      diagnostic = NA_character_
    ),
    .package = "doremifasol"
  )
  expect_match(as.character(outil("x")), "A", fixed = TRUE)
  expect_match(as.character(outil("x")), "[telechargeable]", fixed = TRUE)

  testthat::local_mocked_bindings(
    rechercherDonnees = function(...) data.frame(
      nom_court = "A", libelle = "Données A",
      disponible_telechargement = FALSE, code_r = "telechargerDonnees(\"A\")",
      diagnostic = "Identifiant à vérifier"
    ),
    .package = "doremifasol"
  )
  texte <- as.character(outil("x"))
  expect_match(texte, "Données A", fixed = TRUE)
  expect_match(texte, "[documentaire/non resolu]", fixed = TRUE)
  expect_match(texte, "telechargerDonnees(\"A\")", fixed = TRUE)
  expect_match(texte, "Identifiant à vérifier", fixed = TRUE)

  expect_error(millesimesAnnexes(""), "one dataset identifier")
  expect_error(telechargerAnnexe("", envir = new.env()), "one dataset identifier")
  expect_error(telechargerAnnexe("A", date = 1, envir = new.env()), "single character")
  expect_error(telechargerAnnexe("A", variables = 1, envir = new.env()), "Variables")
  expect_error(telechargerAnnexe("A", variables = NA_character_, envir = new.env()), "cannot contain NA")
  expect_error(telechargerAnnexe("A", envir = NULL), "must be an environment")
  expect_error(telechargerAnnexe(NA_character_, envir = new.env()), "one dataset")
  expect_error(telechargerAnnexe(c("A", "B"), envir = new.env()), "one dataset")
  expect_error(telechargerAnnexe("A", date = c("2024", "2025"), envir = new.env()), "single character")
  expect_error(telechargerAnnexe("A", date = NA_character_, envir = new.env()), "single character")
})

test_that("le téléchargement du chat ne écrase pas et résume les listes", {
  env <- new.env(parent = emptyenv())
  resultat <- telechargerAnnexe(
    "A", envir = env,
    valider = function(...) invisible(TRUE),
    telecharger = function(...) list(table = data.frame(x = 1))
  )
  expect_match(resultat, '"tables":"table"', fixed = TRUE)
  expect_error(
    telechargerAnnexe(
      "A", envir = env,
      valider = function(...) invisible(TRUE),
      telecharger = function(...) data.frame(x = 1)
    ),
    "will not be overwritten"
  )

  env_variables <- new.env(parent = emptyenv())
  resultat_variables <- telechargerAnnexe(
    "a", date = "", variables = list("x", c("y", "z")), envir = env_variables,
    valider = function(...) invisible(TRUE),
    telecharger = function(donnees, date, vars) {
      expect_equal(donnees, "a")
      expect_null(date)
      expect_equal(vars, c("x", "y", "z"))
      data.frame(x = 1)
    }
  )
  expect_match(resultat_variables, '"nom":"A"', fixed = TRUE)
  expect_match(resultat_variables, '"lignes":1', fixed = TRUE)
  expect_match(resultat_variables, '"variables":"x"', fixed = TRUE)
})
