test_that("la résolution exacte et Melodi conserve la provenance", {
  resultat <- resoudre_reference_mcp("ds_prenom", fixture_catalogue_hybride())
  expect_equal(resultat$statut, "resolu")
  expect_setequal(resultat$candidats$nom, c(
    "DS_PRENOM", "DS_PRENOM_2024_CSV_FR", "DS_PRENOM_2025_CSV_FR"
  ))
  prenom <- resultat$candidats[resultat$candidats$nom == "DS_PRENOM", ]
  expect_false(prenom$disponible_telechargement)
  expect_true(prenom$disponible_documentaire)
  expect_equal(prenom$methode_rapprochement, "exact_identifier")
  fichier <- resultat$candidats[resultat$candidats$nom == "DS_PRENOM_2025_CSV_FR", ]
  expect_true(fichier$disponible_telechargement)
  expect_equal(fichier$methode_rapprochement, "melodi_dataset_url")
  expect_match(fichier$justification_rapprochement, "Melodi", fixed = TRUE)
})

test_that("les identifiants inconnus et liens invalides ne sont pas devinés", {
  expect_equal(
    resoudre_reference_mcp("DS_PRENOM_INconnu", fixture_catalogue_hybride())$statut,
    "non_resolu"
  )
  fixture <- fixture_catalogue_hybride()
  fixture[[2]]$lien <- "https://example.org/DS_PRENOM/DS_PRENOM_2025_CSV_FR"
  fixture[[3]]$lien <- "pas une URL"
  resultat <- resoudre_reference_mcp("DS_PRENOM", fixture)
  expect_equal(resultat$candidats$nom, "DS_PRENOM")
  expect_error(resoudre_reference_mcp(NA_character_, fixture), "nonempty")
})

test_that("la recherche regroupe les millésimes et privilégie l'identifiant exact", {
  resultat <- recherche_catalogue_structuree("RP_LOGEMENT", entries = fixture_catalogue_hybride())
  expect_equal(resultat$nom, "RP_LOGEMENT")
  expect_equal(resultat$millesimes, "2024-01-01;2025-01-01")
  expect_true(resultat$disponible_telechargement)
  expect_equal(resultat$rang_local, 1L)
  expect_gte(resultat$score_local, 1000)
})

test_that("la normalisation française et les champs de variables fonctionnent", {
  resultat <- recherche_catalogue_structuree("transport", entries = fixture_catalogue_hybride())
  expect_equal(resultat$nom, "RP_LOGEMENT")
  resultat <- recherche_catalogue_structuree("géographie", entries = fixture_catalogue_hybride())
  expect_true("DS_PRENOM_2025_CSV_FR" %in% resultat$nom)
  expect_equal(nrow(recherche_catalogue_structuree("zzzz", entries = fixture_catalogue_hybride())), 0L)
  expect_equal(nrow(recherche_catalogue_structuree("", entries = fixture_catalogue_hybride())), 4L)
  expect_equal(as.character(recherche_catalogue("")), "[]")
  expect_equal(nrow(recherche_catalogue_structuree("x", entries = list())), 0L)
})

test_that("les relations un-à-plusieurs et les scores nuls sont conservés", {
  fixture <- fixture_catalogue_hybride()
  .fixture2 <- fixture
  .fixture2[[4]]$nom <- "AUTRE_FICHIER"
  .fixture2[[4]]$lien <- "https://api.insee.fr/melodi/file/DS_PRENOM/AUTRE_FICHIER_CSV_FR"
  resultat <- resoudre_reference_mcp("DS_PRENOM", .fixture2)
  expect_true("AUTRE_FICHIER" %in% resultat$candidats$nom)
  expect_equal(sum(resultat$candidats$methode_rapprochement == "melodi_dataset_url"), 3L)
})

test_that("le mode local ne transmet pas la requete a un service externe", {
  client <- new.env(parent = emptyenv())
  client$request <- function(...) stop("MCP must not be called")
  resultat <- rechercherDonnees(
    "RP_LOGEMENT", moteur = "local", entries = fixture_catalogue_hybride(), client = client
  )
  expect_equal(resultat$nom_court[[1]], "RP_LOGEMENT")
})

test_that("la tokenisation gere les phrases francaises et les accents", {
  expect_equal(mots_recherche("prénoms des nouveau-nés"), c("prenoms", "nouveau", "nes"))
  resultat <- recherche_catalogue_structuree("transport principal", entries = fixture_catalogue_hybride())
  expect_equal(resultat$nom, "RP_LOGEMENT")
  resultat <- recherche_catalogue_structuree("géographie prénom", entries = fixture_catalogue_hybride())
  expect_true("DS_PRENOM_2025_CSV_FR" %in% resultat$nom)
})

test_that("le wrapper JSON reste compatible et gère les métadonnées absentes", {
  testthat::local_mocked_bindings(
    ld_complet = fixture_catalogue_hybride,
    .package = "doremifasol"
  )
  resultat <- jsonlite::fromJSON(recherche_catalogue("prénoms"), simplifyVector = FALSE)
  expect_true("DS_PRENOM" %in% vapply(resultat, `[[`, character(1), "nom"))
  expect_equal(as.character(recherche_catalogue("introuvable")), "[]")
  expect_error(recherche_catalogue(nombre = 0), "between 1 and 20")
})
