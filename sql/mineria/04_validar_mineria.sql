/*
===============================================================================
Validación de la minería en Oro
===============================================================================
1) Los extractos CSV de mineria/datos/ coinciden con las vistas de Oro.
2) Los resultados cargados cuadran y se pueden cruzar con las dimensiones.
Ejecutar después de EXEC gold.load_mineria;
===============================================================================
*/

USE DW_Salud;
GO

-- 1) Totales de las vistas de Oro. DEBEN COINCIDIR con los que imprime
--    "python mineria/00_generar_extractos.py":
--      serie_mensual: 119 meses, total 185085
--      paciente_riesgo: 3307 pacientes; positivos 445; costo_total 189314750.05
--      paciente_perfil: 4231 pacientes; total encuentros 185085; costo 525150930.17
SELECT 'serie_mensual' AS vista, COUNT(*) AS filas, SUM(y) AS suma_1, NULL AS suma_2, NULL AS suma_3 FROM gold.vw_mineria_serie_mensual
UNION ALL
SELECT 'paciente_riesgo', COUNT(*), SUM(y_cardiometabolico_nuevo), SUM(costo_total), NULL FROM gold.vw_mineria_paciente_riesgo
UNION ALL
SELECT 'paciente_perfil', COUNT(*), SUM(n_encuentros), SUM(costo_total), SUM(n_diagnosticos) FROM gold.vw_mineria_paciente_perfil;
GO

-- 2) Cifras de control de la carga de resultados (descuadre = 0)
SELECT objeto, filas_leidas, filas_cargadas, filas_leidas - filas_cargadas AS descuadre, estado
FROM ctl.etl_log
WHERE objeto LIKE 'gold.mineria%' AND lote_id = (SELECT MAX(lote_id) FROM ctl.etl_log WHERE objeto LIKE 'gold.mineria%')
ORDER BY log_id;
GO

-- 3) Riesgo: nivel vs tasa real de diagnóstico nuevo (el nivel Alto debe tener la tasa más alta)
SELECT r.nivel_riesgo, COUNT(*) AS pacientes, CAST(AVG(r.prob_riesgo) AS DECIMAL(6,3)) AS prob_media,
       CAST(AVG(CAST(r.real_2022_2026 AS FLOAT)) AS DECIMAL(6,3)) AS tasa_real
FROM gold.mineria_riesgo_paciente r
GROUP BY r.nivel_riesgo
ORDER BY CASE r.nivel_riesgo WHEN 'Alto' THEN 1 WHEN 'Medio' THEN 2 ELSE 3 END;
GO

-- 4) Segmentos por sexo y grupo etario (cruce con dimensiones de Oro)
SELECT s.segmento, p.sexo, COUNT(*) AS pacientes
FROM gold.mineria_segmento_paciente s
JOIN gold.dim_paciente p ON p.paciente_sk = s.paciente_sk
GROUP BY s.segmento, p.sexo
ORDER BY s.segmento, p.sexo;
GO

-- 5) Pronóstico vs real de los últimos 12 meses (prueba) por modelo
SELECT m.modelo, SUM(m.yhat) AS pronosticado, SUM(v.y) AS real
FROM gold.mineria_pronostico m
JOIN gold.vw_mineria_serie_mensual v ON v.ds = m.fecha
WHERE m.tipo = 'prueba'
GROUP BY m.modelo;
GO
