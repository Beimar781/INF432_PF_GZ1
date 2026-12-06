/*
===============================================================================
Validación de la capa Plata
===============================================================================
Ejecutar después de EXEC silver.load_silver;
===============================================================================
*/

USE DW_Salud;
GO

-- 1) Cifras de control del último lote de Plata (diferencia debe ser 0 y leídas = cargadas + rechazadas)
SELECT objeto, filas_leidas, filas_rechazadas, filas_cargadas,
       filas_leidas - filas_cargadas - filas_rechazadas AS descuadre_filas,
       suma_origen, suma_destino, diferencia, estado
FROM ctl.etl_log
WHERE lote_id = (SELECT MAX(lote_id) FROM ctl.etl_log WHERE capa = 'silver')
  AND capa = 'silver'
ORDER BY log_id;
GO

-- 2) Rechazos por tabla y regla del último lote
SELECT tabla, regla, COUNT(*) AS filas
FROM ctl.rechazos
WHERE capa = 'silver' AND lote_id = (SELECT MAX(lote_id) FROM ctl.rechazos WHERE capa = 'silver')
GROUP BY tabla, regla
ORDER BY tabla, regla;
GO

-- 3) Todo lo cargado está dentro de la ventana de estudio. ESPERADO: 0 en cada columna
SELECT
  (SELECT COUNT(*) FROM silver.encounters     WHERE start_date NOT BETWEEN '2017-01-01' AND '2026-11-30') AS enc_fuera,
  (SELECT COUNT(*) FROM silver.conditions     WHERE start_date NOT BETWEEN '2017-01-01' AND '2026-11-30') AS cond_fuera,
  (SELECT COUNT(*) FROM silver.immunizations  WHERE imm_date   NOT BETWEEN '2017-01-01' AND '2026-11-30') AS vac_fuera;
GO

-- 4) Sin huérfanos de paciente. ESPERADO: 0 en cada columna
SELECT
  (SELECT COUNT(*) FROM silver.encounters e    WHERE NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = e.patient_id)) AS enc_huerfanos,
  (SELECT COUNT(*) FROM silver.conditions c    WHERE NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = c.patient_id)) AS cond_huerfanos,
  (SELECT COUNT(*) FROM silver.immunizations i WHERE NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = i.patient_id)) AS vac_huerfanos;
GO

-- 5) Tipos semánticos de las condiciones
SELECT semantic_type, COUNT(*) AS filas FROM silver.conditions GROUP BY semantic_type ORDER BY filas DESC;
GO

-- 6) Cobertura de los catálogos: condiciones/vacunas de Plata sin clasificar en el catálogo. ESPERADO: 0
SELECT
  (SELECT COUNT(DISTINCT c.description) FROM silver.conditions c
     WHERE NOT EXISTS (SELECT 1 FROM silver.cat_condiciones k WHERE k.descripcion_snomed = c.description)) AS condiciones_sin_catalogo,
  (SELECT COUNT(DISTINCT i.description) FROM silver.immunizations i
     WHERE NOT EXISTS (SELECT 1 FROM silver.cat_vacunas k WHERE k.descripcion_vacuna = i.description)) AS vacunas_sin_catalogo;
GO
