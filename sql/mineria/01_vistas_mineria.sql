/*
===============================================================================
Vistas de Oro para minería de datos
===============================================================================
Propósito:
    Entregan a los notebooks (carpeta mineria/) los datos YA preparados desde Oro.
    Los notebooks no leen Bronce ni Plata: solo estas vistas (y las tablas de Oro).

      gold.vw_mineria_serie_mensual   D1 (series de tiempo): encuentros por mes
      gold.vw_mineria_paciente_riesgo D2 (clasificación): quién desarrollará una enfermedad
                                      cardiometabólica nueva en 2022-2026, a partir de lo
                                      observado hasta el 2021-12-31 (sin fuga de información)
      gold.vw_mineria_paciente_perfil D3 (clustering): perfil de uso del servicio por paciente
===============================================================================
*/

USE DW_Salud;
GO

CREATE OR ALTER VIEW gold.vw_mineria_serie_mensual AS
SELECT f.primer_dia_mes AS ds, COUNT(*) AS y
FROM gold.fact_encuentros e
JOIN gold.dim_fecha f ON f.fecha_key = e.fecha_key
GROUP BY f.primer_dia_mes;
GO

CREATE OR ALTER VIEW gold.vw_mineria_paciente_riesgo AS
WITH enc AS (
    SELECT e.paciente_sk, COUNT(*) AS n_encuentros, SUM(e.costo_total) AS costo_total,
           SUM(CASE WHEN t.clase IN ('emergency', 'urgentcare') THEN 1 ELSE 0 END) AS n_urgencias,
           SUM(CASE WHEN t.clase = 'wellness' THEN 1 ELSE 0 END) AS n_preventivos
    FROM gold.fact_encuentros e
    JOIN gold.dim_fecha f ON f.fecha_key = e.fecha_key
    JOIN gold.dim_tipo_encuentro t ON t.tipo_encuentro_sk = e.tipo_encuentro_sk
    WHERE f.fecha <= '2021-12-31'
    GROUP BY e.paciente_sk),
vac AS (
    SELECT v.paciente_sk, COUNT(*) AS n_vacunas
    FROM gold.fact_vacunas v JOIN gold.dim_fecha f ON f.fecha_key = v.fecha_key
    WHERE f.fecha <= '2021-12-31'
    GROUP BY v.paciente_sk),
dx_prev AS (
    SELECT d.paciente_sk, COUNT(*) AS n_dx_previos,
           MAX(CASE WHEN c.categoria = N'Cardiometabólica y renal' THEN 1 ELSE 0 END) AS card_previo
    FROM gold.fact_diagnosticos d
    JOIN gold.dim_fecha f ON f.fecha_key = d.fecha_key
    JOIN gold.dim_condicion c ON c.condicion_sk = d.condicion_sk
    WHERE f.fecha <= '2021-12-31'
    GROUP BY d.paciente_sk),
dx_nuevo AS (
    SELECT DISTINCT d.paciente_sk, 1 AS nuevo
    FROM gold.fact_diagnosticos d
    JOIN gold.dim_fecha f ON f.fecha_key = d.fecha_key
    JOIN gold.dim_condicion c ON c.condicion_sk = d.condicion_sk
    WHERE c.categoria = N'Cardiometabólica y renal' AND f.fecha >= '2022-01-01')
SELECT p.paciente_sk, p.paciente_id, p.sexo, p.raza, p.etnia, p.estado_civil,
       DATEDIFF(YEAR, p.fecha_nacimiento, '2021-12-31')
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.fecha_nacimiento, '2021-12-31'), p.fecha_nacimiento) > '2021-12-31' THEN 1 ELSE 0 END AS edad_2021,
       ISNULL(enc.n_encuentros, 0) AS n_encuentros, ISNULL(enc.costo_total, 0) AS costo_total,
       ISNULL(enc.n_urgencias, 0) AS n_urgencias, ISNULL(enc.n_preventivos, 0) AS n_preventivos,
       ISNULL(vac.n_vacunas, 0) AS n_vacunas, ISNULL(dx_prev.n_dx_previos, 0) AS n_dx_previos,
       ISNULL(dx_nuevo.nuevo, 0) AS y_cardiometabolico_nuevo
FROM gold.dim_paciente p
LEFT JOIN enc ON enc.paciente_sk = p.paciente_sk
LEFT JOIN vac ON vac.paciente_sk = p.paciente_sk
LEFT JOIN dx_prev ON dx_prev.paciente_sk = p.paciente_sk
LEFT JOIN dx_nuevo ON dx_nuevo.paciente_sk = p.paciente_sk
WHERE p.paciente_sk > 0
  AND p.fecha_nacimiento <= '2021-12-31'
  AND (p.fecha_defuncion IS NULL OR p.fecha_defuncion > '2021-12-31')
  AND ISNULL(dx_prev.card_previo, 0) = 0;
GO

CREATE OR ALTER VIEW gold.vw_mineria_paciente_perfil AS
WITH enc AS (
    SELECT e.paciente_sk, COUNT(*) AS n_encuentros, SUM(e.costo_total) AS costo_total,
           SUM(CASE WHEN t.clase IN ('emergency', 'urgentcare') THEN 1 ELSE 0 END) AS n_urgencias,
           SUM(CASE WHEN t.clase = 'wellness' THEN 1 ELSE 0 END) AS n_preventivos
    FROM gold.fact_encuentros e
    JOIN gold.dim_tipo_encuentro t ON t.tipo_encuentro_sk = e.tipo_encuentro_sk
    GROUP BY e.paciente_sk),
vac AS (SELECT paciente_sk, COUNT(*) AS n_vacunas FROM gold.fact_vacunas GROUP BY paciente_sk),
dx AS (
    SELECT d.paciente_sk, COUNT(*) AS n_diagnosticos, SUM(CAST(d.esta_activa AS INT)) AS n_dx_activos,
           COUNT(DISTINCT c.categoria) AS n_categorias
    FROM gold.fact_diagnosticos d JOIN gold.dim_condicion c ON c.condicion_sk = d.condicion_sk
    GROUP BY d.paciente_sk)
SELECT p.paciente_sk, p.paciente_id, p.sexo,
       DATEDIFF(YEAR, p.fecha_nacimiento, ISNULL(p.fecha_defuncion, '2026-11-30'))
         - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.fecha_nacimiento, ISNULL(p.fecha_defuncion, '2026-11-30')), p.fecha_nacimiento)
                     > ISNULL(p.fecha_defuncion, '2026-11-30') THEN 1 ELSE 0 END AS edad,
       p.esta_fallecido,
       enc.n_encuentros, enc.costo_total, enc.n_urgencias, enc.n_preventivos,
       ISNULL(vac.n_vacunas, 0) AS n_vacunas, ISNULL(dx.n_diagnosticos, 0) AS n_diagnosticos,
       ISNULL(dx.n_dx_activos, 0) AS n_dx_activos, ISNULL(dx.n_categorias, 0) AS n_categorias
FROM gold.dim_paciente p
JOIN enc ON enc.paciente_sk = p.paciente_sk
LEFT JOIN vac ON vac.paciente_sk = p.paciente_sk
LEFT JOIN dx ON dx.paciente_sk = p.paciente_sk
WHERE p.paciente_sk > 0;
GO
