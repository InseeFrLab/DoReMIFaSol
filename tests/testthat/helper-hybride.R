# Fixtures partagées par les tests de catalogue et d'API hybride.
fixture_catalogue_hybride <- function() {
  list(
    list(
      nom = "DS_PRENOM", libelle = "Prénoms", collection = "Melodi",
      disponible = FALSE, melodi = TRUE,
      url_documentation = "https://www.insee.fr/fr/statistiques/8595130",
      lien = "https://api.insee.fr/melodi/file/DS_PRENOM/DS_PRENOM_CSV_FR"
    ),
    list(
      nom = "DS_PRENOM_2025_CSV_FR", libelle = "Prénoms", collection = "Melodi",
      date_ref = as.Date("2025-01-01"), disponible = TRUE, melodi = TRUE,
      label_col = list(FIRST_NAME = "Prénom", GEO = "Géographie"),
      lien = "https://api.insee.fr/melodi/file/DS_PRENOM/DS_PRENOM_2025_CSV_FR"
    ),
    list(
      nom = "DS_PRENOM_2024_CSV_FR", libelle = "Prénoms", collection = "Melodi",
      date_ref = as.Date("2024-01-01"), disponible = TRUE, melodi = TRUE,
      lien = "https://api.insee.fr/melodi/file/DS_PRENOM/DS_PRENOM_2024_CSV_FR"
    ),
    list(
      nom = "RP_LOGEMENT", libelle = "Logements ordinaires", collection = "RP",
      date_ref = as.Date("2024-01-01"), disponible = TRUE,
      long_col = list(TRANSM = "Mode de transport principal"),
      lien = "https://www.insee.fr/fr/statistiques/fichier/2024/logement.zip"
    ),
    list(
      nom = "RP_LOGEMENT", libelle = "Logements ordinaires", collection = "RP",
      date_ref = as.Date("2025-01-01"), disponible = FALSE,
      lien = "https://www.insee.fr/fr/statistiques/fichier/2025/logement.zip"
    )
  )
}
