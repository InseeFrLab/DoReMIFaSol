# Tests sur la validité des paramètres, vérifier que la page web s'est bien
# créée étant impossible (?)

test_that("détecte paramètres incorrects", {

  skip_if_not_installed("DT")
  
  expect_error(
    donnees_dispo(entrees = "dix"),
    "is.numeric.+entrees"
  )
  
  expect_error(
    donnees_dispo(pos_filtre = "top"),
    "haut.+bas.+aucun"
  )
  
  expect_warning(
    donnees_dispo(data = iris),
    "`data` pas modifiable"
  )
  
  expect_warning(
    donnees_dispo(colnames = LETTERS),
    "`colnames` pas modifiable"
  )
  
  expect_warning(
    donnees_dispo(rownames = TRUE),
    "`rownames` pas modifiable"
  ) 
  
})

test_that("donnees_dispo accepte les données sans date de référence", {

  skip_if_not_installed("DT")

  testthat::local_mocked_bindings(
    ld_complet = function() {
      list(
        list(
          nom = "AVEC_DATE",
          date_ref = as.Date("2024-01-01"),
          collection = "TEST",
          libelle = "Données datées",
          size = 1,
          melodi = FALSE,
          disponible = TRUE,
          api_rest = FALSE,
          lien = "https://www.insee.fr/fr/statistiques/fichier/123/donnees.zip"
        ),
        list(
          nom = "SANS_DATE",
          date_ref = NULL,
          collection = "TEST",
          libelle = "Données sans date",
          size = 1,
          melodi = TRUE,
          disponible = TRUE,
          api_rest = FALSE,
          url_documentation = "https://example.com/documentation"
        )
      )
    },
    .package = "doremifasol"
  )

  result <- donnees_dispo()

  expect_s3_class(result, "datatables")
  expect_true(
    any(grepl("https://example.com/documentation", result$x$data$page, fixed = TRUE))
  )

})
