test_that("CSV variable selection preserves declared column types", {
  f <- tempfile(fileext = ".csv")
  on.exit(unlink(f), add = TRUE)
  writeLines(
    c("COM,VALUE", paste(as.character(1:200), 1:200, sep = ",")),
    f
  )

  dl <- list(
    result = 0,
    zip = FALSE,
    type = "csv",
    argsImport = list(
      file = f,
      delim = ",",
      col_names = TRUE,
      col_types = readr::cols(
        COM = readr::col_character(),
        VALUE = readr::col_integer()
      )
    ),
    lien = "",
    collection = "TEST",
    nom = "TEST"
  )

  res <- chargerDonnees(dl, vars = "COM")
  expect_type(res$COM, "character")
  expect_identical(res$COM, as.character(1:200))
})

test_that("catalog dates are validated and full dates are supported", {
  old_catalog <- ld_cache_env$ld
  on.exit(ld_cache_env$ld <- old_catalog, add = TRUE)

  ld_cache_env$ld <- list(
    list(nom = "ONE", date_ref = as.Date("2024-01-01")),
    list(nom = "MULTI", date_ref = as.Date("2024-01-01")),
    list(nom = "MULTI", date_ref = as.Date("2024-07-01"))
  )

  expect_error(
    infosDonnees("ONE", "1900", silencieux = TRUE),
    "date sp"
  )
  expect_identical(
    infosDonnees("MULTI", "2024-01-01", silencieux = TRUE)$date_ref,
    as.Date("2024-01-01")
  )
  expect_identical(
    infosDonnees("MULTI", "dernier", silencieux = TRUE)$date_ref,
    as.Date("2024-07-01")
  )
  expect_error(
    infosDonnees("MULTI", "2024", silencieux = TRUE),
    "infra-annuelles"
  )
})

test_that("ISO character dates are valid catalog vintages", {
  old_catalog <- ld_cache_env$ld
  on.exit(ld_cache_env$ld <- old_catalog, add = TRUE)
  ld_cache_env$ld <- list(
    list(nom = "X", date_ref = "2024-01-01"),
    list(nom = "X", date_ref = "2024-07-01")
  )

  expect_identical(
    infosDonnees("X", "dernier", silencieux = TRUE)$date_ref,
    "2024-07-01"
  )
  expect_identical(
    millesimesDisponibles("X"),
    c("2024-01-01", "2024-07-01")
  )
})

test_that("API dates remain query parameters", {
  old_catalog <- ld_cache_env$ld
  on.exit(ld_cache_env$ld <- old_catalog, add = TRUE)
  ld_cache_env$ld <- list(
    list(nom = "API", api_rest = TRUE, date_ref = NULL)
  )

  expect_identical(
    infosDonnees("API", "2024-01-15")$nom,
    "API"
  )
})

test_that("empty successful JSON responses return empty tables", {
  f <- tempfile(fileext = ".json")
  on.exit(unlink(f), add = TRUE)
  writeLines(
    paste0(
      '{"header":{"statut":200,"message":"OK","total":0},',
      '"unitesLegales":[]}'
    ),
    f
  )

  res <- chargerDonneesJson(f)
  expect_length(res, 2)
  expect_true(all(vapply(res, is.data.frame, logical(1))))
  expect_true(all(vapply(res, nrow, integer(1)) == 0))
})

test_that("SIRENE fixtures are parsed without network access", {
  siren <- chargerDonneesJson(
    testthat::test_path("fixtures/sirene_siren_000001.json"),
    "SIRENE_SIREN"
  )
  siret <- chargerDonneesJson(
    testthat::test_path("fixtures/sirene_siret_000001.json"),
    "SIRENE_SIRET"
  )

  expect_length(siren, 2)
  expect_length(siret, 5)
  expect_true(all(vapply(siren, is.data.frame, logical(1))))
  expect_true(all(vapply(siret, is.data.frame, logical(1))))
})

test_that("sparse JSON records keep empty nested tables", {
  f <- tempfile(fileext = ".json")
  on.exit(unlink(f), add = TRUE)
  writeLines(
    paste0(
      '{"header":{"statut":200,"total":1},',
      '"unitesLegales":[{"siren":"1"}]}'
    ),
    f
  )
  res <- chargerDonneesJson(f)
  expect_equal(nrow(res$unitesExistantes), 1)
  expect_s3_class(res$periodesUnitesLegales, "data.frame")
  expect_equal(nrow(res$periodesUnitesLegales), 0)

  writeLines(
    paste0(
      '{"header":{"statut":200,"total":1},',
      '"etablissements":[{"siret":"1","siren":"1"}]}'
    ),
    f
  )
  res <- chargerDonneesJson(f, "SIRENE_SIRET")
  expect_equal(nrow(res$etablissement), 1)
  expect_true(all(vapply(res[-1], function(x) {
    is.data.frame(x) && nrow(x) == 0
  }, logical(1))))
})

test_that("JSON pages with different fields are aligned by name", {
  f1 <- tempfile(fileext = ".json")
  f2 <- tempfile(fileext = ".json")
  on.exit(unlink(c(f1, f2)), add = TRUE)
  writeLines(
    '{"header":{"statut":200,"total":2},"unitesLegales":[{"siren":"1"}]}',
    f1
  )
  writeLines(
    paste0(
      '{"header":{"statut":200,"total":2},"unitesLegales":[{',
      '"siren":"2","statutDiffusionUniteLegale":"O",',
      '"periodesUniteLegale":[{"dateDebut":"2024-01-01"}]}]}'
    ),
    f2
  )

  res <- chargerDonneesJson(c(f1, f2))
  expect_identical(
    names(res$unitesExistantes),
    c("siren", "statutDiffusionUniteLegale")
  )
  expect_identical(res$unitesExistantes$siren, c("1", "2"))
  expect_identical(res$unitesExistantes$statutDiffusionUniteLegale, c(NA, "O"))
  expect_identical(names(res$periodesUnitesLegales), c("siren", "dateDebut"))
  expect_equal(nrow(res$periodesUnitesLegales), 1)
})

test_that("malformed JSON and failed JSON downloads are explicit errors", {
  f <- tempfile(fileext = ".json")
  on.exit(unlink(f), add = TRUE)
  writeLines("not json", f)
  expect_error(chargerDonneesJson(f), "Impossible de lire")

  writeLines(
    '{"header":{"statut":404,"message":"Not found"},"unitesLegales":[]}',
    f
  )
  dl <- list(
    result = NULL,
    type = "json",
    argsImport = list(fichier = f)
  )
  expect_error(chargerDonnees(dl), "erreur 404 - Not found")

  writeLines('{"header":{"statut":200,"total":1}}', f)
  expect_error(chargerDonneesJson(f), "incompl")

  writeLines(
    '{"header":{"statut":200,"total":1},"unitesLegales":[]}',
    f
  )
  expect_error(chargerDonneesJson(f), "incompl")
})

test_that("HTTP download failures are returned without a partial file", {
  dir <- tempfile()
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)

  testthat::local_mocked_bindings(
    infosDonnees = function(...) {
      list(
        nom = "TEST", api_rest = FALSE, disponible = TRUE,
        zip = FALSE, big_zip = FALSE, lien = "https://example.com/test.csv",
        type = "csv", md5 = "unused", collection = "TEST"
      )
    },
    .package = "doremifasol"
  )
  testthat::local_mocked_bindings(
    has_internet = function() TRUE,
    .package = "curl"
  )
  httr2::local_mocked_responses(
    list(
      httr2::response(status_code = 503),
      httr2::response(status_code = 503)
    )
  )

  dl <- telechargerFichier("TEST", telDir = dir)
  expect_null(dl$result)
  expect_equal(dl$message, 503)
  expect_false(file.exists(file.path(dir, "test.csv")))
  expect_error(chargerDonnees(dl), "erreur 503")

  # Un echec de rafraichissement ne doit pas detruire l'ancien cache.
  writeLines("cache original", file.path(dir, "test.csv"))
  dl_cache <- telechargerFichier("TEST", telDir = dir)
  expect_null(dl_cache$result)
  expect_equal(dl_cache$message, 503)
  expect_identical(readLines(file.path(dir, "test.csv")), "cache original")
})

test_that("API request failures are not imported as data", {
  dir <- tempfile()
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  old_token <- Sys.getenv("INSEE_API_TOKEN", unset = NA_character_)
  on.exit({
    if (is.na(old_token)) {
      Sys.unsetenv("INSEE_API_TOKEN")
    } else {
      Sys.setenv(INSEE_API_TOKEN = old_token)
    }
  }, add = TRUE)
  Sys.setenv(INSEE_API_TOKEN = "test")

  testthat::local_mocked_bindings(
    infosDonnees = function(...) {
      list(
        nom = "SIRENE_SIREN", api_rest = TRUE, disponible = TRUE,
        zip = FALSE, big_zip = FALSE, lien = "https://example.com/api",
        type = "json", collection = "SIRENE"
      )
    },
    .package = "doremifasol"
  )
  testthat::local_mocked_bindings(
    has_internet = function() TRUE,
    .package = "curl"
  )
  httr2::local_mocked_responses(
    list(httr2::response(status_code = 500))
  )

  dl <- telechargerFichier("SIRENE_SIREN", telDir = dir)
  expect_null(dl$result)
  expect_equal(dl$message, 500)
  expect_error(chargerDonnees(dl), "erreur 500")
})

test_that("API retries are bounded", {
  req <- request_api_sirene("https://example.com", "token", nbTentatives = 2)
  expect_equal(req$policies$retry_max_tries, 2)
  expect_equal(req$policies$retry_max_wait, 300)
  expect_true(req$policies$retry_on_failure)
})

test_that("API pagination follows cursors and writes every page", {
  dir <- tempfile()
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  old_token <- Sys.getenv("INSEE_API_TOKEN", unset = NA_character_)
  on.exit({
    if (is.na(old_token)) {
      Sys.unsetenv("INSEE_API_TOKEN")
    } else {
      Sys.setenv(INSEE_API_TOKEN = old_token)
    }
  }, add = TRUE)
  Sys.setenv(INSEE_API_TOKEN = "test")

  testthat::local_mocked_bindings(
    infosDonnees = function(...) {
      list(
        nom = "SIRENE_SIREN", api_rest = TRUE, disponible = TRUE,
        zip = FALSE, big_zip = FALSE, lien = "https://example.com/api",
        type = "json", collection = "SIRENE"
      )
    },
    .package = "doremifasol"
  )
  testthat::local_mocked_bindings(
    has_internet = function() TRUE,
    .package = "curl"
  )

  bodies <- c(
    paste0(
      '{"header":{"statut":200,"total":1001,"curseurSuivant":"next"},',
      '"unitesLegales":[]}'
    ),
    '{"header":{"statut":200,"total":1001},"unitesLegales":[]}'
  )
  calls <- 0
  urls <- character()
  testthat::local_mocked_bindings(
    requeteApiSirene = function(url, fichier, token, ...) {
      calls <<- calls + 1
      urls <<- c(urls, url)
      writeLines(bodies[[calls]], fichier)
      httr2::response(
        status_code = 200,
        body = charToRaw(bodies[[calls]]),
        headers = list(`content-type` = "application/json")
      )
    },
    .package = "doremifasol"
  )

  dl <- telechargerFichier(
    "SIRENE_SIREN",
    telDir = dir,
    argsApi = list(nombre = 1001)
  )
  expect_equal(dl$result, 0)
  expect_equal(calls, 2)
  expect_length(dl$argsImport$fichier, 2)
  expect_true(all(file.exists(dl$argsImport$fichier)))
  expect_true(grepl("curseur=next", urls[[2]], fixed = TRUE))
})

test_that("API pagination stops at the first failed page", {
  dir <- tempfile()
  dir.create(dir)
  on.exit(unlink(dir, recursive = TRUE), add = TRUE)
  old_token <- Sys.getenv("INSEE_API_TOKEN", unset = NA_character_)
  on.exit({
    if (is.na(old_token)) {
      Sys.unsetenv("INSEE_API_TOKEN")
    } else {
      Sys.setenv(INSEE_API_TOKEN = old_token)
    }
  }, add = TRUE)
  Sys.setenv(INSEE_API_TOKEN = "test")

  testthat::local_mocked_bindings(
    infosDonnees = function(...) {
      list(
        nom = "SIRENE_SIREN", api_rest = TRUE, disponible = TRUE,
        zip = FALSE, big_zip = FALSE, lien = "https://example.com/api",
        type = "json", collection = "SIRENE"
      )
    },
    .package = "doremifasol"
  )
  testthat::local_mocked_bindings(
    has_internet = function() TRUE,
    .package = "curl"
  )

  first_body <- paste0(
    '{"header":{"statut":200,"total":2001,"curseurSuivant":"next"},',
    '"unitesLegales":[]}'
  )
  calls <- 0
  testthat::local_mocked_bindings(
    requeteApiSirene = function(url, fichier, token, ...) {
      calls <<- calls + 1
      if (calls == 1) {
        writeLines(first_body, fichier)
        httr2::response(
          status_code = 200,
          body = charToRaw(first_body),
          headers = list(`content-type` = "application/json")
        )
      } else {
        httr2::response(status_code = 503)
      }
    },
    .package = "doremifasol"
  )

  dl <- telechargerFichier(
    "SIRENE_SIREN",
    telDir = dir,
    argsApi = list(nombre = 2001)
  )
  expect_null(dl$result)
  expect_equal(dl$message, 503)
  expect_equal(calls, 2)
  expect_error(chargerDonnees(dl), "erreur 503")

  first_body <- paste0(
    '{"header":{"statut":200,"total":2001},',
    '"unitesLegales":[]}'
  )
  calls <- 0
  dl_sans_curseur <- telechargerFichier(
    "SIRENE_SIREN",
    telDir = dir,
    argsApi = list(nombre = 2001)
  )
  expect_null(dl_sans_curseur$result)
  expect_match(dl_sans_curseur$message, "curseur")
  expect_equal(calls, 1)
  expect_error(chargerDonnees(dl_sans_curseur), "curseur")
})

test_that("successor lookup only treats 404 as an empty result", {
  testthat::local_mocked_bindings(
    telechargerFichier = function(...) list(result = NULL, message = 404),
    .package = "doremifasol"
  )
  expect_s3_class(sucesseurs_quiet("12345678900001"), "data.frame")
})

test_that("successor lookup propagates unexpected errors", {
  testthat::local_mocked_bindings(
    telechargerFichier = function(...) stop("network down"),
    .package = "doremifasol"
  )
  expect_error(sucesseurs_quiet("12345678900001"), "network down")
})

test_that("successor lookup does not hide missing import files", {
  testthat::local_mocked_bindings(
    telechargerFichier = function(...) {
      list(
        result = 0, zip = FALSE, type = "json",
        argsImport = list(
          fichier = tempfile(fileext = ".json"),
          nom = "SIRENE_SIRET_LIENS"
        )
      )
    },
    .package = "doremifasol"
  )
  expect_error(sucesseurs_quiet("12345678900001"), "introuvable")
})
