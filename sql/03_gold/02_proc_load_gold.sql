/*
===============================================================================
Procedimiento almacenado: gold.load_gold  (Plata -> Oro)
===============================================================================
Propósito:
    Carga el modelo dimensional a partir de Plata. Es re-ejecutable
    (idempotente): ejecutarlo dos veces seguidas deja exactamente lo mismo.

    1) Dimensiones, con SCD tipo 1 mediante MERGE:
         - fila nueva en el origen        -> se inserta (recibe una llave SK nueva)
         - fila existente con cambios     -> se SOBRESCRIBE el atributo (sin historia)
         - fila sin cambios               -> no se toca (la SK se mantiene estable)
       dim_fecha se genera con GENERATE_SERIES; dim_grupo_etario es fija.
    2) Hechos: se vacían (TRUNCATE) y se recargan completos; cada hecho busca la
       SK de sus dimensiones y usa -1 (miembro desconocido) si no la encuentra.
    3) Cifras de control en ctl.etl_log: filas del origen = filas cargadas, y suma
       de montos origen = destino. Si algo no cuadra, el procedimiento falla.

Uso:
    EXEC gold.load_gold;
===============================================================================
*/

USE DW_Salud;
GO

CREATE OR ALTER PROCEDURE gold.load_gold
    @lote_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @propio BIT = 0, @inicio_total DATETIME2 = SYSDATETIME(), @t DATETIME2,
            @objeto NVARCHAR(100) = N'', @leidas BIGINT, @carg BIGINT, @s_or DECIMAL(18,2), @s_de DECIMAL(18,2),
            @desc BIGINT, @msg NVARCHAR(400);

    IF @lote_id IS NULL
    BEGIN
        EXEC ctl.sp_iniciar_lote @tipo = 'gold', @lote_id = @lote_id OUTPUT;
        SET @propio = 1;
    END;

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Cargando la capa Oro (modelo estrella)';
        PRINT '================================================';

        ---------------------------------------------------------------------
        -- DIMENSIONES
        ---------------------------------------------------------------------
        -- dim_fecha (generada): se agregan las fechas que falten
        SET @objeto = N'gold.dim_fecha'; SET @t = SYSDATETIME();
        INSERT INTO gold.dim_fecha (fecha_key, fecha, anio, trimestre, mes, nombre_mes, anio_mes, primer_dia_mes,
                                    dia, dia_semana, nombre_dia, es_fin_de_semana)
        SELECT YEAR(d.f) * 10000 + MONTH(d.f) * 100 + DAY(d.f), d.f, YEAR(d.f), DATEPART(QUARTER, d.f), MONTH(d.f),
               CHOOSE(MONTH(d.f), N'Enero', N'Febrero', N'Marzo', N'Abril', N'Mayo', N'Junio', N'Julio', N'Agosto',
                      N'Septiembre', N'Octubre', N'Noviembre', N'Diciembre'),
               CONVERT(CHAR(7), d.f, 126), DATEFROMPARTS(YEAR(d.f), MONTH(d.f), 1), DAY(d.f),
               (DATEDIFF(DAY, '19000101', d.f) % 7) + 1,                 -- 1900-01-01 fue lunes
               CHOOSE((DATEDIFF(DAY, '19000101', d.f) % 7) + 1, N'Lunes', N'Martes', N'Miércoles', N'Jueves', N'Viernes', N'Sábado', N'Domingo'),
               CASE WHEN (DATEDIFF(DAY, '19000101', d.f) % 7) >= 5 THEN 1 ELSE 0 END
        FROM GENERATE_SERIES(0, DATEDIFF(DAY, '2017-01-01', '2026-12-31')) g
        CROSS APPLY (SELECT DATEADD(DAY, g.value, CAST('2017-01-01' AS DATE)) AS f) d
        WHERE NOT EXISTS (SELECT 1 FROM gold.dim_fecha x WHERE x.fecha_key = YEAR(d.f) * 10000 + MONTH(d.f) * 100 + DAY(d.f));
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_fecha;
        SET @leidas = DATEDIFF(DAY, '2017-01-01', '2026-12-31') + 1;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' fechas';

        -- dim_paciente (SCD1)
        SET @objeto = N'gold.dim_paciente'; SET @t = SYSDATETIME();
        MERGE gold.dim_paciente AS t
        USING (SELECT p.patient_id AS paciente_id,
                      CASE p.gender WHEN 'M' THEN N'Masculino' WHEN 'F' THEN N'Femenino' ELSE N'Sin dato' END AS sexo,
                      p.birth_date AS fecha_nacimiento, CAST(YEAR(p.birth_date) AS SMALLINT) AS anio_nacimiento,
                      p.race AS raza, p.ethnicity AS etnia, p.marital_status AS estado_civil,
                      p.county AS condado, p.city AS ciudad, p.state AS estado,
                      CAST(CASE WHEN p.death_date IS NULL THEN 0 ELSE 1 END AS BIT) AS esta_fallecido,
                      p.death_date AS fecha_defuncion
               FROM silver.patients p) AS s
        ON t.paciente_id = s.paciente_id
        WHEN MATCHED AND EXISTS (
             SELECT s.sexo, s.fecha_nacimiento, s.raza, s.etnia, s.estado_civil, s.condado, s.ciudad, s.estado, s.esta_fallecido, s.fecha_defuncion
             EXCEPT
             SELECT t.sexo, t.fecha_nacimiento, t.raza, t.etnia, t.estado_civil, t.condado, t.ciudad, t.estado, t.esta_fallecido, t.fecha_defuncion)
        THEN UPDATE SET sexo = s.sexo, fecha_nacimiento = s.fecha_nacimiento, anio_nacimiento = s.anio_nacimiento,
                        raza = s.raza, etnia = s.etnia, estado_civil = s.estado_civil, condado = s.condado,
                        ciudad = s.ciudad, estado = s.estado, esta_fallecido = s.esta_fallecido,
                        fecha_defuncion = s.fecha_defuncion, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
             INSERT (paciente_id, sexo, fecha_nacimiento, anio_nacimiento, raza, etnia, estado_civil, condado, ciudad, estado, esta_fallecido, fecha_defuncion)
             VALUES (s.paciente_id, s.sexo, s.fecha_nacimiento, s.anio_nacimiento, s.raza, s.etnia, s.estado_civil, s.condado, s.ciudad, s.estado, s.esta_fallecido, s.fecha_defuncion);
        SELECT @leidas = COUNT(*) FROM silver.patients;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_paciente;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_centro (SCD1)
        SET @objeto = N'gold.dim_centro'; SET @t = SYSDATETIME();
        MERGE gold.dim_centro AS t
        USING (SELECT organization_id AS centro_id, name AS nombre, city AS ciudad, state AS estado FROM silver.organizations) AS s
        ON t.centro_id = s.centro_id
        WHEN MATCHED AND EXISTS (SELECT s.nombre, s.ciudad, s.estado EXCEPT SELECT t.nombre, t.ciudad, t.estado)
        THEN UPDATE SET nombre = s.nombre, ciudad = s.ciudad, estado = s.estado, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN INSERT (centro_id, nombre, ciudad, estado) VALUES (s.centro_id, s.nombre, s.ciudad, s.estado);
        SELECT @leidas = COUNT(*) FROM silver.organizations;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_centro;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_profesional (SCD1)
        SET @objeto = N'gold.dim_profesional'; SET @t = SYSDATETIME();
        MERGE gold.dim_profesional AS t
        USING (SELECT provider_id AS profesional_id, speciality AS especialidad,
                      CASE gender WHEN 'M' THEN N'Masculino' WHEN 'F' THEN N'Femenino' ELSE N'Sin dato' END AS sexo
               FROM silver.providers) AS s
        ON t.profesional_id = s.profesional_id
        WHEN MATCHED AND EXISTS (SELECT s.especialidad, s.sexo EXCEPT SELECT t.especialidad, t.sexo)
        THEN UPDATE SET especialidad = s.especialidad, sexo = s.sexo, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN INSERT (profesional_id, especialidad, sexo) VALUES (s.profesional_id, s.especialidad, s.sexo);
        SELECT @leidas = COUNT(*) FROM silver.providers;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_profesional;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_aseguradora (SCD1)
        SET @objeto = N'gold.dim_aseguradora'; SET @t = SYSDATETIME();
        MERGE gold.dim_aseguradora AS t
        USING (SELECT payer_id AS aseguradora_id, name AS nombre, COALESCE(ownership, N'SIN DATO') AS tipo FROM silver.payers) AS s
        ON t.aseguradora_id = s.aseguradora_id
        WHEN MATCHED AND EXISTS (SELECT s.nombre, s.tipo EXCEPT SELECT t.nombre, t.tipo)
        THEN UPDATE SET nombre = s.nombre, tipo = s.tipo, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN INSERT (aseguradora_id, nombre, tipo) VALUES (s.aseguradora_id, s.nombre, s.tipo);
        SELECT @leidas = COUNT(*) FROM silver.payers;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_aseguradora;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_tipo_encuentro (SCD1)
        SET @objeto = N'gold.dim_tipo_encuentro'; SET @t = SYSDATETIME();
        MERGE gold.dim_tipo_encuentro AS t
        USING (SELECT c.clase,
                      CASE c.clase WHEN 'wellness' THEN N'Control preventivo' WHEN 'ambulatory' THEN N'Ambulatorio'
                           WHEN 'outpatient' THEN N'Consulta externa' WHEN 'urgentcare' THEN N'Atención de urgencia'
                           WHEN 'emergency' THEN N'Emergencia' WHEN 'inpatient' THEN N'Internación'
                           WHEN 'home' THEN N'Atención domiciliaria' WHEN 'virtual' THEN N'Telemedicina'
                           WHEN 'hospice' THEN N'Cuidados paliativos' WHEN 'snf' THEN N'Centro de enfermería especializada'
                           ELSE c.clase END AS descripcion
               FROM (SELECT DISTINCT encounter_class AS clase FROM silver.encounters) c) AS s
        ON t.clase = s.clase
        WHEN MATCHED AND EXISTS (SELECT s.descripcion EXCEPT SELECT t.descripcion)
        THEN UPDATE SET descripcion = s.descripcion, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN INSERT (clase, descripcion) VALUES (s.clase, s.descripcion);
        SELECT @leidas = COUNT(DISTINCT encounter_class) FROM silver.encounters;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_tipo_encuentro;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_condicion (SCD1): catálogo de condiciones + código SNOMED observado
        SET @objeto = N'gold.dim_condicion'; SET @t = SYSDATETIME();
        MERGE gold.dim_condicion AS t
        USING (SELECT k.descripcion_snomed, cod.codigo AS codigo_snomed,
                      CASE WHEN RIGHT(k.descripcion_snomed, 1) = ')' AND CHARINDEX('(', k.descripcion_snomed) > 0
                           THEN RTRIM(LEFT(k.descripcion_snomed, LEN(k.descripcion_snomed) - CHARINDEX('(', REVERSE(k.descripcion_snomed))))
                           ELSE k.descripcion_snomed END AS enfermedad,
                      k.tipo_semantico, k.categoria, k.campana_sugerida
               FROM silver.cat_condiciones k
               LEFT JOIN (SELECT description, MIN(code) AS codigo FROM silver.conditions GROUP BY description) cod
                      ON cod.description = k.descripcion_snomed) AS s
        ON t.descripcion_snomed = s.descripcion_snomed
        WHEN MATCHED AND EXISTS (SELECT s.codigo_snomed, s.enfermedad, s.tipo_semantico, s.categoria, s.campana_sugerida
                                 EXCEPT SELECT t.codigo_snomed, t.enfermedad, t.tipo_semantico, t.categoria, t.campana_sugerida)
        THEN UPDATE SET codigo_snomed = s.codigo_snomed, enfermedad = s.enfermedad, tipo_semantico = s.tipo_semantico,
                        categoria = s.categoria, campana_sugerida = s.campana_sugerida, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
             INSERT (descripcion_snomed, codigo_snomed, enfermedad, tipo_semantico, categoria, campana_sugerida)
             VALUES (s.descripcion_snomed, s.codigo_snomed, s.enfermedad, s.tipo_semantico, s.categoria, s.campana_sugerida);
        SELECT @leidas = COUNT(*) FROM silver.cat_condiciones;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_condicion;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        -- dim_vacuna (SCD1)
        SET @objeto = N'gold.dim_vacuna'; SET @t = SYSDATETIME();
        MERGE gold.dim_vacuna AS t
        USING (SELECT k.descripcion_vacuna, cod.codigo AS codigo_cvx, k.enfermedad_objetivo, k.grupo_objetivo
               FROM silver.cat_vacunas k
               LEFT JOIN (SELECT description, MIN(code) AS codigo FROM silver.immunizations GROUP BY description) cod
                      ON cod.description = k.descripcion_vacuna) AS s
        ON t.descripcion_vacuna = s.descripcion_vacuna
        WHEN MATCHED AND EXISTS (SELECT s.codigo_cvx, s.enfermedad_objetivo, s.grupo_objetivo
                                 EXCEPT SELECT t.codigo_cvx, t.enfermedad_objetivo, t.grupo_objetivo)
        THEN UPDATE SET codigo_cvx = s.codigo_cvx, enfermedad_objetivo = s.enfermedad_objetivo,
                        grupo_objetivo = s.grupo_objetivo, dwh_fecha_actualiza = SYSDATETIME()
        WHEN NOT MATCHED BY TARGET THEN
             INSERT (descripcion_vacuna, codigo_cvx, enfermedad_objetivo, grupo_objetivo)
             VALUES (s.descripcion_vacuna, s.codigo_cvx, s.enfermedad_objetivo, s.grupo_objetivo);
        SELECT @leidas = COUNT(*) FROM silver.cat_vacunas;
        SELECT @carg = COUNT(*) - 1 FROM gold.dim_vacuna;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        ---------------------------------------------------------------------
        -- HECHOS (se recargan completos)
        ---------------------------------------------------------------------
        TRUNCATE TABLE gold.fact_encuentros;
        TRUNCATE TABLE gold.fact_diagnosticos;
        TRUNCATE TABLE gold.fact_vacunas;

        -- fact_encuentros
        SET @objeto = N'gold.fact_encuentros'; SET @t = SYSDATETIME();
        INSERT INTO gold.fact_encuentros (fecha_key, paciente_sk, grupo_etario_sk, centro_sk, profesional_sk, aseguradora_sk,
               tipo_encuentro_sk, encuentro_id, edad_anios, duracion_min, costo_base, costo_total, cobertura_aseguradora, pago_paciente)
        SELECT YEAR(e.start_date) * 10000 + MONTH(e.start_date) * 100 + DAY(e.start_date),
               ISNULL(dp.paciente_sk, -1), ISNULL(g.grupo_etario_sk, -1), ISNULL(dc.centro_sk, -1),
               ISNULL(dpr.profesional_sk, -1), ISNULL(da.aseguradora_sk, -1), ISNULL(dt.tipo_encuentro_sk, -1),
               e.encounter_id, CASE WHEN a.edad >= 0 THEN a.edad END, e.duration_min, e.base_cost, e.total_claim_cost,
               e.payer_coverage, e.total_claim_cost - e.payer_coverage
        FROM silver.encounters e
        JOIN silver.patients p ON p.patient_id = e.patient_id
        CROSS APPLY (SELECT DATEDIFF(YEAR, p.birth_date, e.start_date)
                          - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.birth_date, e.start_date), p.birth_date) > e.start_date THEN 1 ELSE 0 END AS edad) a
        LEFT JOIN gold.dim_paciente dp ON dp.paciente_id = e.patient_id
        LEFT JOIN gold.dim_grupo_etario g ON g.grupo_etario_sk > 0 AND a.edad BETWEEN g.edad_min AND g.edad_max
        LEFT JOIN gold.dim_centro dc ON dc.centro_id = e.organization_id
        LEFT JOIN gold.dim_profesional dpr ON dpr.profesional_id = e.provider_id
        LEFT JOIN gold.dim_aseguradora da ON da.aseguradora_id = e.payer_id
        LEFT JOIN gold.dim_tipo_encuentro dt ON dt.clase = e.encounter_class;
        SELECT @leidas = COUNT(*), @s_or = SUM(total_claim_cost) FROM silver.encounters;
        SELECT @carg = COUNT(*), @s_de = SUM(costo_total),
               @desc = SUM(CASE WHEN centro_sk = -1 THEN 1 ELSE 0 END)
        FROM gold.fact_encuentros;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg, @s_or, @s_de,
             @mensaje = N'';
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas (centro desconocido: ' + CAST(@desc AS NVARCHAR(20)) + ')';

        -- fact_diagnosticos (solo enfermedades: tipo semántico "disorder")
        SET @objeto = N'gold.fact_diagnosticos'; SET @t = SYSDATETIME();
        INSERT INTO gold.fact_diagnosticos (fecha_key, paciente_sk, grupo_etario_sk, centro_sk, condicion_sk, encuentro_id,
               edad_anios, duracion_dias, esta_activa)
        SELECT YEAR(c.start_date) * 10000 + MONTH(c.start_date) * 100 + DAY(c.start_date),
               ISNULL(dp.paciente_sk, -1), ISNULL(g.grupo_etario_sk, -1), ISNULL(dc.centro_sk, -1), ISNULL(dk.condicion_sk, -1),
               c.encounter_id, CASE WHEN a.edad >= 0 THEN a.edad END,
               CASE WHEN c.stop_date IS NOT NULL THEN DATEDIFF(DAY, c.start_date, c.stop_date) END,
               CASE WHEN c.stop_date IS NULL THEN 1 ELSE 0 END
        FROM silver.conditions c
        JOIN silver.patients p ON p.patient_id = c.patient_id
        CROSS APPLY (SELECT DATEDIFF(YEAR, p.birth_date, c.start_date)
                          - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.birth_date, c.start_date), p.birth_date) > c.start_date THEN 1 ELSE 0 END AS edad) a
        LEFT JOIN gold.dim_paciente dp ON dp.paciente_id = c.patient_id
        LEFT JOIN gold.dim_grupo_etario g ON g.grupo_etario_sk > 0 AND a.edad BETWEEN g.edad_min AND g.edad_max
        LEFT JOIN gold.dim_condicion dk ON dk.descripcion_snomed = c.description
        LEFT JOIN silver.encounters e ON e.encounter_id = c.encounter_id
        LEFT JOIN gold.dim_centro dc ON dc.centro_id = e.organization_id
        WHERE c.semantic_type = 'disorder';
        SELECT @leidas = COUNT(*) FROM silver.conditions WHERE semantic_type = 'disorder';
        SELECT @carg = COUNT(*), @desc = SUM(CASE WHEN condicion_sk = -1 THEN 1 ELSE 0 END) FROM gold.fact_diagnosticos;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas (condición desconocida: ' + CAST(@desc AS NVARCHAR(20)) + ')';

        -- fact_vacunas
        SET @objeto = N'gold.fact_vacunas'; SET @t = SYSDATETIME();
        INSERT INTO gold.fact_vacunas (fecha_key, paciente_sk, grupo_etario_sk, centro_sk, vacuna_sk, encuentro_id, edad_anios, costo)
        SELECT YEAR(i.imm_date) * 10000 + MONTH(i.imm_date) * 100 + DAY(i.imm_date),
               ISNULL(dp.paciente_sk, -1), ISNULL(g.grupo_etario_sk, -1), ISNULL(dc.centro_sk, -1), ISNULL(dv.vacuna_sk, -1),
               i.encounter_id, CASE WHEN a.edad >= 0 THEN a.edad END, i.base_cost
        FROM silver.immunizations i
        JOIN silver.patients p ON p.patient_id = i.patient_id
        CROSS APPLY (SELECT DATEDIFF(YEAR, p.birth_date, i.imm_date)
                          - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, p.birth_date, i.imm_date), p.birth_date) > i.imm_date THEN 1 ELSE 0 END AS edad) a
        LEFT JOIN gold.dim_paciente dp ON dp.paciente_id = i.patient_id
        LEFT JOIN gold.dim_grupo_etario g ON g.grupo_etario_sk > 0 AND a.edad BETWEEN g.edad_min AND g.edad_max
        LEFT JOIN gold.dim_vacuna dv ON dv.descripcion_vacuna = i.description
        LEFT JOIN silver.encounters e ON e.encounter_id = i.encounter_id
        LEFT JOIN gold.dim_centro dc ON dc.centro_id = e.organization_id;
        SELECT @leidas = COUNT(*), @s_or = SUM(base_cost) FROM silver.immunizations;
        SELECT @carg = COUNT(*), @s_de = SUM(costo), @desc = SUM(CASE WHEN vacuna_sk = -1 THEN 1 ELSE 0 END) FROM gold.fact_vacunas;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg, @s_or, @s_de;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas (vacuna desconocida: ' + CAST(@desc AS NVARCHAR(20)) + ')';

        -- Control global: filas origen = filas cargadas y montos iguales
        IF EXISTS (SELECT 1 FROM ctl.etl_log WHERE lote_id = @lote_id AND capa = 'gold'
                   AND (filas_leidas <> filas_cargadas OR ISNULL(diferencia, 0) <> 0))
            THROW 50002, 'Control de cifras: Plata y Oro no cuadran (filas o montos).', 1;

        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'OK';
        PRINT '================================================';
        PRINT 'Oro cargada en ' + CAST(DATEDIFF(SECOND, @inicio_total, SYSDATETIME()) AS NVARCHAR(10)) + ' segundos';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        SET @msg = LEFT(ERROR_MESSAGE(), 400);
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @inicio_total, @estado = 'ERROR', @mensaje = @msg;
        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'ERROR';
        PRINT 'ERROR al cargar Oro: ' + @msg;
        THROW;
    END CATCH;
END;
GO
