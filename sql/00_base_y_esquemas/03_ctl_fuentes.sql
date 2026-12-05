/*
===============================================================================
Lista de archivos de las fuentes (generada por data/00_preparar_datos.py)
NO editar a mano: se regenera al ejecutar el script de preparación.
===============================================================================
*/

USE DW_Salud;
GO

TRUNCATE TABLE ctl.fuentes;
GO

INSERT INTO ctl.fuentes (fuente, archivo, tabla_destino, orden) VALUES
    ('clinico', 'patients.csv', 'bronze.cli_patients', 1),
    ('clinico', 'encounters_p01.csv', 'bronze.cli_encounters', 1),
    ('clinico', 'encounters_p02.csv', 'bronze.cli_encounters', 2),
    ('clinico', 'encounters_p03.csv', 'bronze.cli_encounters', 3),
    ('clinico', 'encounters_p04.csv', 'bronze.cli_encounters', 4),
    ('clinico', 'encounters_p05.csv', 'bronze.cli_encounters', 5),
    ('clinico', 'encounters_p06.csv', 'bronze.cli_encounters', 6),
    ('clinico', 'conditions_p01.csv', 'bronze.cli_conditions', 1),
    ('clinico', 'conditions_p02.csv', 'bronze.cli_conditions', 2),
    ('clinico', 'immunizations.csv', 'bronze.cli_immunizations', 1),
    ('administrativo', 'organizations.csv', 'bronze.adm_organizations', 1),
    ('administrativo', 'providers.csv', 'bronze.adm_providers', 1),
    ('administrativo', 'payers.csv', 'bronze.adm_payers', 1),
    ('referencia', 'catalogo_condiciones.csv', 'bronze.ref_cat_condiciones', 1),
    ('referencia', 'catalogo_vacunas.csv', 'bronze.ref_cat_vacunas', 1);
GO
