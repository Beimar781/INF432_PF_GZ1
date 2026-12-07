/*
===============================================================================
Consultas analíticas sobre la capa Oro (INF432 - Proyecto Final)
===============================================================================
Todas leen únicamente esquema gold. Cada una indica la pregunta de negocio y
la técnica SQL. Incluye GROUP BY ROLLUP / CUBE / GROUPING SETS y funciones de
ventana (LAG, RANK, DENSE_RANK, SUM OVER, AVG OVER, NTILE, PERCENT_RANK).
===============================================================================
*/

USE DW_Salud;
GO

-- C1 ---------------------------------------------------------------------------
-- Pregunta: ¿cuántos encuentros y cuánto costo hay por año y tipo de encuentro,
--           con subtotales por año y total general?
-- Técnica : GROUP BY ROLLUP + GROUPING()
SELECT CASE WHEN GROUPING(f.anio) = 1 THEN N'TOTAL GENERAL' ELSE CAST(f.anio AS NVARCHAR(10)) END AS anio,
       CASE WHEN GROUPING(t.descripcion) = 1 THEN N'Subtotal' ELSE t.descripcion END AS tipo_encuentro,
       COUNT(*)                     AS encuentros,
       CAST(SUM(e.costo_total) AS DECIMAL(18,2)) AS costo_total
FROM gold.fact_encuentros e
JOIN gold.dim_fecha f           ON f.fecha_key = e.fecha_key
JOIN gold.dim_tipo_encuentro t  ON t.tipo_encuentro_sk = e.tipo_encuentro_sk
GROUP BY ROLLUP (f.anio, t.descripcion)
ORDER BY GROUPING(f.anio), f.anio, GROUPING(t.descripcion), encuentros DESC;
GO

-- C2 ---------------------------------------------------------------------------
-- Pregunta: población atendida por sexo y grupo etario (todas las combinaciones
--           de subtotales) para dimensionar campañas por edad y sexo.
-- Técnica : GROUP BY CUBE sobre 2 dimensiones
SELECT CASE WHEN GROUPING(g.grupo) = 1 THEN N'Todos los grupos' ELSE g.grupo END AS grupo_etario,
       CASE WHEN GROUPING(p.sexo)  = 1 THEN N'Ambos sexos'      ELSE p.sexo  END AS sexo,
       COUNT(DISTINCT e.paciente_sk) AS pacientes,
       COUNT(*)                      AS encuentros
FROM gold.fact_encuentros e
JOIN gold.dim_paciente p       ON p.paciente_sk = e.paciente_sk
JOIN gold.dim_grupo_etario g   ON g.grupo_etario_sk = e.grupo_etario_sk
GROUP BY CUBE (g.grupo, p.sexo)
ORDER BY GROUPING(g.grupo), MIN(g.orden), GROUPING(p.sexo), p.sexo;
GO

-- C3 ---------------------------------------------------------------------------
-- Pregunta: ¿cómo evolucionan los encuentros mensuales respecto al mes anterior
--           y al mismo mes del año anterior, y cuál es el acumulado del año?
-- Técnica : LAG, SUM() OVER (PARTITION BY ... ORDER BY ...), AVG móvil de 3 meses
WITH mensual AS (
    SELECT f.anio, f.mes, f.anio_mes, COUNT(*) AS encuentros
    FROM gold.fact_encuentros e
    JOIN gold.dim_fecha f ON f.fecha_key = e.fecha_key
    GROUP BY f.anio, f.mes, f.anio_mes
)
SELECT anio_mes, encuentros,
       LAG(encuentros, 1)  OVER (ORDER BY anio, mes) AS mes_anterior,
       CAST(100.0 * (encuentros - LAG(encuentros, 1) OVER (ORDER BY anio, mes))
            / NULLIF(LAG(encuentros, 1) OVER (ORDER BY anio, mes), 0) AS DECIMAL(8,1)) AS var_mensual_pct,
       LAG(encuentros, 12) OVER (ORDER BY anio, mes) AS mismo_mes_anio_previo,
       SUM(encuentros)     OVER (PARTITION BY anio ORDER BY mes) AS acumulado_anio,
       CAST(AVG(encuentros * 1.0) OVER (ORDER BY anio, mes ROWS BETWEEN 2 PRECEDING AND CURRENT ROW) AS DECIMAL(10,1)) AS media_movil_3m
FROM mensual
ORDER BY anio, mes;
GO

-- C4 ---------------------------------------------------------------------------
-- Pregunta: las 5 enfermedades más frecuentes de cada categoría de campaña, con
--           su participación dentro de la categoría.
-- Técnica : DENSE_RANK() OVER (PARTITION BY categoria), participación con SUM OVER
WITH base AS (
    SELECT c.categoria, c.enfermedad, c.campana_sugerida,
           COUNT(*) AS casos, COUNT(DISTINCT d.paciente_sk) AS pacientes
    FROM gold.fact_diagnosticos d
    JOIN gold.dim_condicion c ON c.condicion_sk = d.condicion_sk
    GROUP BY c.categoria, c.enfermedad, c.campana_sugerida
), rk AS (
    SELECT *, DENSE_RANK() OVER (PARTITION BY categoria ORDER BY casos DESC) AS posicion,
           CAST(100.0 * casos / SUM(casos) OVER (PARTITION BY categoria) AS DECIMAL(6,1)) AS pct_en_categoria
    FROM base
)
SELECT categoria, posicion, enfermedad, casos, pacientes, pct_en_categoria, campana_sugerida
FROM rk
WHERE posicion <= 5
ORDER BY categoria, posicion, enfermedad;
GO

-- C5 ---------------------------------------------------------------------------
-- Pregunta: ¿qué centros concentran el costo y cómo se ordenan por cuartil de
--           costo y por costo medio por encuentro?
-- Técnica : NTILE, RANK, PERCENT_RANK, % acumulado (Pareto) con SUM OVER
WITH centro AS (
    SELECT c.nombre AS centro, COUNT(*) AS encuentros,
           SUM(e.costo_total) AS costo_total,
           AVG(e.costo_total) AS costo_medio
    FROM gold.fact_encuentros e
    JOIN gold.dim_centro c ON c.centro_sk = e.centro_sk
    GROUP BY c.nombre
)
SELECT TOP (20)
       RANK() OVER (ORDER BY costo_total DESC) AS ranking,
       centro, encuentros,
       CAST(costo_total AS DECIMAL(18,2)) AS costo_total,
       CAST(costo_medio AS DECIMAL(12,2)) AS costo_medio,
       NTILE(4) OVER (ORDER BY costo_total DESC) AS cuartil_costo,
       CAST(PERCENT_RANK() OVER (ORDER BY costo_medio) AS DECIMAL(5,3)) AS percentil_costo_medio,
       CAST(100.0 * SUM(costo_total) OVER (ORDER BY costo_total DESC ROWS UNBOUNDED PRECEDING)
            / SUM(costo_total) OVER () AS DECIMAL(6,1)) AS pct_acumulado
FROM centro
ORDER BY ranking;
GO

-- C6 ---------------------------------------------------------------------------
-- Pregunta: cobertura de vacunación por vacuna, año y total, con subtotales
--           parciales solo donde interesan (por vacuna, por año y total).
-- Técnica : GROUPING SETS
SELECT CASE WHEN GROUPING(v.descripcion_vacuna) = 1 THEN N'(todas)' ELSE v.descripcion_vacuna END AS vacuna,
       CASE WHEN GROUPING(f.anio) = 1 THEN N'(todos)' ELSE CAST(f.anio AS NVARCHAR(10)) END AS anio,
       COUNT(*) AS dosis,
       COUNT(DISTINCT x.paciente_sk) AS pacientes_vacunados
FROM gold.fact_vacunas x
JOIN gold.dim_vacuna v ON v.vacuna_sk = x.vacuna_sk
JOIN gold.dim_fecha f  ON f.fecha_key = x.fecha_key
GROUP BY GROUPING SETS ((v.descripcion_vacuna, f.anio), (v.descripcion_vacuna), (f.anio), ())
ORDER BY GROUPING(v.descripcion_vacuna), dosis DESC, GROUPING(f.anio), f.anio;
GO

-- C7 ---------------------------------------------------------------------------
-- Pregunta: dentro de cada aseguradora, ¿qué parte del costo paga el paciente
--           y cómo cambió respecto al año anterior?
-- Técnica : ROLLUP + LAG sobre el resultado agregado (CTE)
WITH x AS (
    SELECT a.nombre AS aseguradora, f.anio,
           SUM(e.costo_total) AS costo, SUM(e.pago_paciente) AS paga_paciente
    FROM gold.fact_encuentros e
    JOIN gold.dim_aseguradora a ON a.aseguradora_sk = e.aseguradora_sk
    JOIN gold.dim_fecha f       ON f.fecha_key = e.fecha_key
    GROUP BY a.nombre, f.anio
)
SELECT aseguradora, anio,
       CAST(costo AS DECIMAL(18,2)) AS costo,
       CAST(100.0 * paga_paciente / NULLIF(costo, 0) AS DECIMAL(6,1)) AS pct_paga_paciente,
       CAST(100.0 * paga_paciente / NULLIF(costo, 0)
            - LAG(100.0 * paga_paciente / NULLIF(costo, 0)) OVER (PARTITION BY aseguradora ORDER BY anio) AS DECIMAL(6,1)) AS cambio_pp_vs_anio_previo
FROM x
ORDER BY aseguradora, anio;
GO
