/*
===============================================================================
Validación de la capa Oro
===============================================================================
Ejecutar después de EXEC gold.load_gold;
===============================================================================
*/

USE DW_Salud;
GO

-- 1) Cifras de control del último lote de Oro (diferencia = 0; leídas = cargadas)
SELECT objeto, filas_leidas, filas_cargadas, filas_leidas - filas_cargadas AS descuadre,
       suma_origen, suma_destino, diferencia, estado
FROM ctl.etl_log
WHERE capa = 'gold' AND lote_id = (SELECT MAX(lote_id) FROM ctl.etl_log WHERE capa = 'gold')
ORDER BY log_id;
GO

-- 2) Filas por tabla de Oro (sin contar el miembro desconocido -1 en dimensiones)
SELECT 'dim_fecha' AS tabla, COUNT(*) - 1 AS filas FROM gold.dim_fecha UNION ALL
SELECT 'dim_paciente', COUNT(*) - 1 FROM gold.dim_paciente UNION ALL
SELECT 'dim_grupo_etario', COUNT(*) - 1 FROM gold.dim_grupo_etario UNION ALL
SELECT 'dim_centro', COUNT(*) - 1 FROM gold.dim_centro UNION ALL
SELECT 'dim_profesional', COUNT(*) - 1 FROM gold.dim_profesional UNION ALL
SELECT 'dim_aseguradora', COUNT(*) - 1 FROM gold.dim_aseguradora UNION ALL
SELECT 'dim_tipo_encuentro', COUNT(*) - 1 FROM gold.dim_tipo_encuentro UNION ALL
SELECT 'dim_condicion', COUNT(*) - 1 FROM gold.dim_condicion UNION ALL
SELECT 'dim_vacuna', COUNT(*) - 1 FROM gold.dim_vacuna UNION ALL
SELECT 'fact_encuentros', COUNT(*) FROM gold.fact_encuentros UNION ALL
SELECT 'fact_diagnosticos', COUNT(*) FROM gold.fact_diagnosticos UNION ALL
SELECT 'fact_vacunas', COUNT(*) FROM gold.fact_vacunas;
GO

-- 3) Hechos que apuntan al miembro desconocido (-1) por dimensión
SELECT 'fact_encuentros' AS hecho,
       SUM(CASE WHEN paciente_sk = -1 THEN 1 ELSE 0 END) AS paciente,
       SUM(CASE WHEN grupo_etario_sk = -1 THEN 1 ELSE 0 END) AS grupo_etario,
       SUM(CASE WHEN centro_sk = -1 THEN 1 ELSE 0 END) AS centro,
       SUM(CASE WHEN profesional_sk = -1 THEN 1 ELSE 0 END) AS profesional,
       SUM(CASE WHEN aseguradora_sk = -1 THEN 1 ELSE 0 END) AS aseguradora,
       SUM(CASE WHEN tipo_encuentro_sk = -1 THEN 1 ELSE 0 END) AS tipo
FROM gold.fact_encuentros
UNION ALL
SELECT 'fact_diagnosticos', SUM(CASE WHEN paciente_sk = -1 THEN 1 ELSE 0 END), SUM(CASE WHEN grupo_etario_sk = -1 THEN 1 ELSE 0 END),
       SUM(CASE WHEN centro_sk = -1 THEN 1 ELSE 0 END), NULL, NULL, SUM(CASE WHEN condicion_sk = -1 THEN 1 ELSE 0 END)
FROM gold.fact_diagnosticos
UNION ALL
SELECT 'fact_vacunas', SUM(CASE WHEN paciente_sk = -1 THEN 1 ELSE 0 END), SUM(CASE WHEN grupo_etario_sk = -1 THEN 1 ELSE 0 END),
       SUM(CASE WHEN centro_sk = -1 THEN 1 ELSE 0 END), NULL, NULL, SUM(CASE WHEN vacuna_sk = -1 THEN 1 ELSE 0 END)
FROM gold.fact_vacunas;
GO

-- 4) Las llaves de negocio no se repiten en las dimensiones. ESPERADO: 0 filas
SELECT 'dim_paciente' AS dim, paciente_id AS clave, COUNT(*) AS n FROM gold.dim_paciente GROUP BY paciente_id HAVING COUNT(*) > 1
UNION ALL SELECT 'dim_centro', centro_id, COUNT(*) FROM gold.dim_centro GROUP BY centro_id HAVING COUNT(*) > 1
UNION ALL SELECT 'dim_condicion', descripcion_snomed, COUNT(*) FROM gold.dim_condicion GROUP BY descripcion_snomed HAVING COUNT(*) > 1;
GO

-- 5) Integridad: FK activas y verificadas (is_not_trusted = 0 en todas). ESPERADO: 0 filas
SELECT name, OBJECT_NAME(parent_object_id) AS tabla FROM sys.foreign_keys
WHERE SCHEMA_NAME(schema_id) = 'gold' AND (is_disabled = 1 OR is_not_trusted = 1);
GO

-- 6) Muestra: encuentros y costo por año y grupo de edad
SELECT f.anio, g.grupo, COUNT(*) AS encuentros, CAST(SUM(e.costo_total) AS DECIMAL(18,2)) AS costo_total
FROM gold.fact_encuentros e
JOIN gold.dim_fecha f ON f.fecha_key = e.fecha_key
JOIN gold.dim_grupo_etario g ON g.grupo_etario_sk = e.grupo_etario_sk
WHERE f.anio IN (2024, 2025)
GROUP BY f.anio, g.grupo, g.orden
ORDER BY f.anio, g.orden;
GO
