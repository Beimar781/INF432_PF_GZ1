/*
===============================================================================
Validación de la capa Bronce
===============================================================================
Compara las filas cargadas con las esperadas y comprueba que Bronce no contiene
columnas con datos personales. Ejecutar después de EXEC bronze.load_bronze;
Los conteos esperados corresponden a los archivos de data/processed.
===============================================================================
*/

USE DW_Salud;
GO

;WITH esperado AS (
    SELECT 'bronze.cli_patients' AS tabla, 4606 AS filas UNION ALL
    SELECT 'bronze.cli_encounters', 268392 UNION ALL
    SELECT 'bronze.cli_conditions', 165800 UNION ALL
    SELECT 'bronze.cli_immunizations', 66589 UNION ALL
    SELECT 'bronze.adm_organizations', 1058 UNION ALL
    SELECT 'bronze.adm_providers', 1058 UNION ALL
    SELECT 'bronze.adm_payers', 10 UNION ALL
    SELECT 'bronze.ref_cat_condiciones', 295 UNION ALL
    SELECT 'bronze.ref_cat_vacunas', 25
), real AS (
    SELECT 'bronze.cli_patients' AS tabla, COUNT(*) AS filas FROM bronze.cli_patients UNION ALL
    SELECT 'bronze.cli_encounters', COUNT(*) FROM bronze.cli_encounters UNION ALL
    SELECT 'bronze.cli_conditions', COUNT(*) FROM bronze.cli_conditions UNION ALL
    SELECT 'bronze.cli_immunizations', COUNT(*) FROM bronze.cli_immunizations UNION ALL
    SELECT 'bronze.adm_organizations', COUNT(*) FROM bronze.adm_organizations UNION ALL
    SELECT 'bronze.adm_providers', COUNT(*) FROM bronze.adm_providers UNION ALL
    SELECT 'bronze.adm_payers', COUNT(*) FROM bronze.adm_payers UNION ALL
    SELECT 'bronze.ref_cat_condiciones', COUNT(*) FROM bronze.ref_cat_condiciones UNION ALL
    SELECT 'bronze.ref_cat_vacunas', COUNT(*) FROM bronze.ref_cat_vacunas
)
SELECT e.tabla, e.filas AS esperado, r.filas AS cargado,
       CASE WHEN e.filas = r.filas THEN 'OK' ELSE 'REVISAR' END AS estado
FROM esperado e JOIN real r ON r.tabla = e.tabla
ORDER BY e.tabla;
GO

-- Ninguna columna de Bronce debe contener datos personales
-- ESPERADO: 0 filas
SELECT t.name AS tabla, c.name AS columna
FROM sys.columns c
JOIN sys.tables t ON t.object_id = c.object_id AND t.schema_id = SCHEMA_ID('bronze')
WHERE c.name IN ('ssn','drivers','passport','prefix','first','middle','last','suffix',
                 'maiden','address','phone','zip','lat','lon','birthplace');
GO

-- Bitácora del último lote
SELECT TOP (20) log_id, lote_id, capa, objeto, filas_cargadas, estado, inicio, fin
FROM ctl.etl_log ORDER BY log_id DESC;
GO
