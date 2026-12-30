library(doremifasol)

context("consulter")

test_that("url web correctes", {
  
  expect_equal(
    consulter(donnees = "BPE_ENS", url_only = TRUE),
    "https://www.insee.fr/fr/statistiques/8217527"
  )
  
  expect_equal(
    consulter("RP_LOGEMENT", date = "2016", url_only = TRUE),
    "https://www.insee.fr/fr/statistiques/4229099"
  )  
  
})
