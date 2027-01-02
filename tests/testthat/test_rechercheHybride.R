fixture_client_mcp <- function(erreur = FALSE, mal_formee = FALSE) {
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    if (erreur) stop("network unavailable")
    if (mal_formee) return(list(content = list(list(type = "text", text = "not json"))))
    expect_equal(method, "tools/call")
    expect_equal(params$name, "search_melodi_datasets")
    list(
      structuredContent = list(results = list(
        list(
          dataset_id = "DS_PRENOM", dataset_columns = "FIRST_NAME Prénom",
          dataset_description = list(content = "Prénoms", lang = "fr"),
          dataset_score = 0
        ),
        list(
          dataset_id = "INCONNU_MCP", dataset_columns = "",
          dataset_description = list(content = "Inconnu", lang = "fr"),
          dataset_score = NA_real_
        )
      ))
    )
  }
  client
}

test_that("le mode local ne fait aucun appel MCP", {
  client <- new.env(parent = emptyenv())
  client$request <- function(...) stop("MCP must not be called")
  resultat <- rechercherDonnees(
    "prénoms", moteur = "local", entries = fixture_catalogue_hybride(), client = client
  )
  expect_s3_class(resultat, "data.frame")
  expect_true(all(c("nom_court", "score_local", "rang_local") %in% names(resultat)))
})

test_that("le mode MCP résout les références et conserve les non résolus", {
  resultat <- rechercherDonnees(
    "prénoms", moteur = "mcp", entries = fixture_catalogue_hybride(),
    client = fixture_client_mcp()
  )
  expect_true("DS_PRENOM_2025_CSV_FR" %in% resultat$nom_court)
  ligne <- resultat[resultat$identifiant_mcp == "INCONNU_MCP", ]
  expect_equal(ligne$statut_resolution, "non_resolu")
  expect_true(is.na(ligne$disponible_telechargement))
  expect_match(ligne$diagnostic, "sans correspondance", ignore.case = TRUE)
  expect_equal(resultat$score_mcp[1], 0)
})

test_that("le mode hybride fusionne les rangs sansAdditionner les scores", {
  resultat <- rechercherDonnees(
    "prénoms", moteur = "hybride", entries = fixture_catalogue_hybride(),
    client = fixture_client_mcp()
  )
  expect_true(all(c("score_local", "score_mcp", "score_rrf", "rang_local", "rang_mcp") %in% names(resultat)))
  expect_true(all(is.finite(resultat$score_rrf)))
  ligne <- resultat[resultat$nom_court == "DS_PRENOM_2025_CSV_FR", ]
  expect_equal(ligne$provenance, "local+mcp")
  expect_equal(ligne$identifiant_mcp, "DS_PRENOM")
  expect_equal(ligne$score_mcp, 0)
})

test_that("un identifiant exact reste premier après la fusion hybride", {
  client <- new.env(parent = emptyenv())
  client$request <- function(method, params) {
    list(structuredContent = list(results = list(
      list(dataset_id = "DS_PRENOM", dataset_description = list(content = "Prénoms")),
      list(dataset_id = "RP_LOGEMENT", dataset_description = list(content = "Logements"))
    )))
  }
  resultat <- rechercherDonnees(
    "RP_LOGEMENT", moteur = "hybride", entries = fixture_catalogue_hybride(),
    client = client
  )
  expect_equal(resultat$nom_court[[1]], "RP_LOGEMENT")
  expect_equal(resultat$rang_local[[1]], 1L)
  expect_equal(resultat$rang_mcp[[1]], 2L)

  mcp <- rechercherDonnees(
    "RP_LOGEMENT", moteur = "mcp", entries = fixture_catalogue_hybride(),
    client = client
  )
  expect_equal(mcp$nom_court[[1]], "RP_LOGEMENT")
})

test_that("les scores MCP nuls et absents restent numériques ou NA", {
  resultat <- rechercherDonnees(
    "prénoms", moteur = "mcp", entries = fixture_catalogue_hybride(),
    client = fixture_client_mcp()
  )
  expect_true(is.numeric(resultat$score_mcp))
  expect_true(any(resultat$score_mcp == 0, na.rm = TRUE))
  expect_true(any(is.na(resultat$score_mcp)))
})

test_that("une panne MCP rejoint le repli local en mode hybride", {
  resultat <- rechercherDonnees(
    "prénoms", moteur = "hybride", entries = fixture_catalogue_hybride(),
    client = fixture_client_mcp(erreur = TRUE)
  )
  expect_equal(attr(resultat, "fallback"), "local")
  expect_match(resultat$diagnostic[[1]], "repli local", fixed = TRUE)
  expect_error(
    rechercherDonnees(
      "prénoms", moteur = "mcp", entries = fixture_catalogue_hybride(),
      client = fixture_client_mcp(erreur = TRUE)
    ),
    "MCP search failed"
  )
})

test_that("les réponses MCP texte JSON sont lues", {
  client <- new.env(parent = emptyenv())
  client$request <- function(...) {
    list(content = list(list(
      type = "text",
      text = '{"results":[{"dataset_id":"DS_PRENOM","dataset_description":{"content":"Prénoms","lang":"fr"},"dataset_score":0}]}'
    )))
  }
  resultat <- rechercherDonnees(
    "prénoms", moteur = "mcp", entries = fixture_catalogue_hybride(), client = client
  )
  expect_true("DS_PRENOM" %in% resultat$nom_court)
  expect_equal(resultat$score_mcp[[1]], 0)
})

test_that("un libellé MCP absent ne produit pas de NA dans le chat", {
  client <- new.env(parent = emptyenv())
  client$request <- function(...) {
    list(structuredContent = list(results = list(
      list(dataset_id = "INCONNU_MCP", dataset_description = list())
    )))
  }
  resultat <- rechercherDonnees(
    "inconnu", moteur = "mcp", entries = fixture_catalogue_hybride(), client = client
  )
  expect_equal(resultat$libelle[[1]], "INCONNU_MCP")
  expect_true(is.character(tools_recherche_hybride()[[1]]@name))
})

test_that("les réponses MCP mal formées sont explicites", {
  expect_error(
    rechercherDonnees(
      "prénoms", moteur = "mcp", entries = fixture_catalogue_hybride(),
      client = fixture_client_mcp(mal_formee = TRUE)
    ),
    "Malformed MCP JSON"
  )
})

test_that("le code généré est littéral, validé et jamais exécuté", {
  resultat <- data.frame(
    nom_court = "RP_LOGEMENT", disponible_telechargement = TRUE,
    api_rest = FALSE, disponible = TRUE, stringsAsFactors = FALSE
  )
  genere <- generer_code_telechargement(
    resultat, date = "2024", vars = "COMMUNE",
    valider = function(...) list(nom = "RP_LOGEMENT", api_rest = FALSE, date_ref = as.Date("2024-01-01"))
  )
  expect_equal(
    genere,
    'doremifasol::telechargerDonnees(donnees = "RP_LOGEMENT", date = "2024", vars = "COMMUNE")'
  )
  expect_no_error(parse(text = genere))
  injection <- resultat
  injection$nom_court <- 'RP_LOGEMENT"); system("echo malicious"); #'
  expect_true(is.na(generer_code_telechargement(
    injection, valider = function(...) stop("invalid")
  )))
  expect_true(is.na(generer_code_telechargement(
    resultat, date = "2024", valider = function(...) list(nom = "RP_LOGEMENT", api_rest = FALSE)
  )))
})

test_that("le benchmark peut désactiver la génération de code", {
  resultat <- rechercherDonnees(
    "RP_LOGEMENT", moteur = "local", entries = fixture_catalogue_hybride(),
    code_telechargement = FALSE
  )
  expect_true(all(is.na(resultat$code_r)))
  expect_error(
    rechercherDonnees(
      "RP_LOGEMENT", moteur = "local", entries = fixture_catalogue_hybride(),
      code_telechargement = NA
    ),
    "code_telechargement"
  )
})

test_that("un millésime ambigu ne produit pas de code validé", {
  entries <- list(
    list(nom = "X", disponible = TRUE, date_ref = as.Date("2024-01-01")),
    list(nom = "X", disponible = TRUE, date_ref = as.Date("2025-01-01"))
  )
  ligne <- data.frame(nom_court = "X", disponible_telechargement = TRUE, api_rest = FALSE)
  expect_true(is.na(generer_code_telechargement(ligne, entries = entries)))
  expect_match(
    generer_code_telechargement(ligne, date = "2024", entries = entries),
    'date = "2024"', fixed = TRUE
  )
})

test_that("la sentinelle Melodi 1900 n'est pas proposée comme millésime", {
  entries <- list(list(
    nom = "DS_PRENOM_2025_CSV_FR", disponible = TRUE,
    date_ref = as.Date("1900-01-01"),
    lien = "https://api.insee.fr/melodi/file/DS_PRENOM/DS_PRENOM_2025_CSV_FR"
  ))
  ligne <- data.frame(
    nom_court = "DS_PRENOM_2025_CSV_FR", disponible_telechargement = TRUE,
    api_rest = FALSE, date_ref_suspecte = TRUE
  )
  expect_true(is.na(generer_code_telechargement(ligne, entries = entries)))
  expect_true(is.na(generer_code_telechargement(ligne, date = "1900-01-01", entries = entries)))
})

test_that("les variables et arguments API invalides bloquent le code", {
  ligne <- data.frame(
    nom_court = "RP_LOGEMENT", disponible_telechargement = TRUE,
    api_rest = FALSE, date_ref_suspecte = FALSE
  )
  valider_ok <- function(...) list(nom = "RP_LOGEMENT", api_rest = FALSE,
                                   date_ref = as.Date("2024-01-01"), disponible = TRUE)
  expect_true(is.na(generer_code_telechargement(
    ligne, vars = c("COMMUNE", NA_character_), valider = valider_ok
  )))
  api <- data.frame(
    nom_court = "SIRENE_SIREN", disponible_telechargement = TRUE,
    api_rest = TRUE, date_ref_suspecte = FALSE
  )
  expect_true(is.na(generer_code_telechargement(
    api, argsApi = list(q = NA_character_),
    valider = function(...) list(nom = "SIRENE_SIREN", api_rest = TRUE)
  )))
})

test_that("les API REST exigent des paramètres explicites", {
  resultat <- data.frame(
    nom_court = "SIRENE_SIREN", disponible_telechargement = TRUE,
    api_rest = TRUE, disponible = TRUE, stringsAsFactors = FALSE
  )
  expect_true(is.na(generer_code_telechargement(
    resultat, valider = function(...) list(nom = "SIRENE_SIREN")
  )))
  code <- generer_code_telechargement(
    resultat, argsApi = list(q = "siren:123"), valider = function(...) list(nom = "SIRENE_SIREN", api_rest = TRUE)
  )
  expect_match(code, "argsApi", fixed = TRUE)
  expect_no_error(parse(text = code))
})
