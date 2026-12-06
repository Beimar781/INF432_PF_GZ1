/*
===============================================================================
Procedimiento almacenado: silver.load_silver  (Bronce -> Plata)
===============================================================================
Propósito:
    Limpia, tipa y estandariza los datos de Bronce y los carga en Plata.

    Pasos por tabla:
      1. Se calculan en una tabla temporal los valores tipados (TRY_CONVERT, TRIM,
         estandarización) y la marca de duplicado.
      2. Se asigna a cada fila el PRIMER motivo de rechazo que incumple (si lo hay).
      3. Las filas con motivo se registran en ctl.rechazos; las demás pasan a Plata.
      4. Se escribe la bitácora (ctl.etl_log) con cifras de control:
         leídas = cargadas + rechazadas, y suma de montos origen = destino.

    Reglas de calidad (código de la regla = columna "regla" de ctl.rechazos):
      PAC-01 id nulo | PAC-02 duplicado | PAC-03 fecha de nacimiento inválida o futura
      PAC-04 defunción anterior al nacimiento
      ENC-01 id nulo | ENC-02 duplicado | ENC-03 paciente nulo | ENC-04 fecha inválida
      ENC-05 fuera de la ventana de estudio | ENC-06 fin anterior al inicio
      ENC-07 costo negativo | ENC-08 paciente huérfano (no existe en silver.patients)
      CON-01 paciente nulo | CON-02 código o descripción nulos | CON-03 fecha inválida
      CON-04 fuera de la ventana | CON-05 fin anterior al inicio | CON-06 duplicado
      CON-07 paciente huérfano
      IMM-01..IMM-06 equivalentes para vacunas (IMM-05 = costo negativo)
      ADM-01 id nulo | ADM-02 duplicado (organizaciones, profesionales, aseguradoras)
      CAT-01 clave nula | CAT-02 duplicado (catálogos)

    Regla de deduplicación: de varias filas con la misma clave de negocio se
    conserva la de carga más reciente (dwh_fecha_carga); las demás se rechazan
    con la regla "duplicado".

    La ventana de estudio sale de ctl.config (ventana_inicio / ventana_fin).
    Es re-ejecutable: vacía cada tabla de Plata (TRUNCATE) antes de cargar.

Uso:
    EXEC silver.load_silver;
===============================================================================
*/

USE DW_Salud;
GO

CREATE OR ALTER PROCEDURE silver.load_silver
    @lote_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @propio BIT = 0,
            @inicio_total DATETIME2 = SYSDATETIME(),
            @t DATETIME2, @tabla NVARCHAR(100) = N'',
            @vi DATE = (SELECT TRY_CONVERT(DATE, valor) FROM ctl.config WHERE clave = 'ventana_inicio'),
            @vf DATE = (SELECT TRY_CONVERT(DATE, valor) FROM ctl.config WHERE clave = 'ventana_fin'),
            @leidas BIGINT, @rech BIGINT, @carg BIGINT, @s_or DECIMAL(18,2), @s_de DECIMAL(18,2),
            @est NVARCHAR(20), @msg NVARCHAR(400);

    IF @lote_id IS NULL
    BEGIN
        EXEC ctl.sp_iniciar_lote @tipo = 'silver', @lote_id = @lote_id OUTPUT;
        SET @propio = 1;
    END;

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Cargando la capa Plata (ventana ' + CONVERT(NVARCHAR(10), @vi) + ' a ' + CONVERT(NVARCHAR(10), @vf) + ')';
        PRINT '================================================';

        -- Orden: primero pacientes (las demás tablas verifican que el paciente exista)
        TRUNCATE TABLE silver.immunizations;
        TRUNCATE TABLE silver.conditions;
        TRUNCATE TABLE silver.encounters;
        TRUNCATE TABLE silver.patients;
        TRUNCATE TABLE silver.organizations;
        TRUNCATE TABLE silver.providers;
        TRUNCATE TABLE silver.payers;
        TRUNCATE TABLE silver.cat_condiciones;
        TRUNCATE TABLE silver.cat_vacunas;

        ---------------------------------------------------------------------
        -- 1) PACIENTES
        ---------------------------------------------------------------------
        SET @tabla = N'silver.patients'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#p') IS NOT NULL DROP TABLE #p;
        ;WITH x AS (
            SELECT NULLIF(TRIM(id), '') AS patient_id,
                   TRY_CONVERT(DATE, NULLIF(TRIM(birthdate), '')) AS birth_date,
                   TRY_CONVERT(DATE, NULLIF(TRIM(deathdate), '')) AS death_date,
                   CASE UPPER(TRIM(marital)) WHEN 'M' THEN N'Casado/a' WHEN 'S' THEN N'Soltero/a' ELSE N'Sin dato' END AS marital_status,
                   CASE LOWER(TRIM(race)) WHEN 'white' THEN N'Blanca' WHEN 'black' THEN N'Negra' WHEN 'asian' THEN N'Asiática'
                        WHEN 'native' THEN N'Nativa' WHEN 'other' THEN N'Otra' ELSE N'Sin dato' END AS race,
                   CASE LOWER(TRIM(ethnicity)) WHEN 'hispanic' THEN N'Hispano' WHEN 'nonhispanic' THEN N'No hispano' ELSE N'Sin dato' END AS ethnicity,
                   CASE UPPER(TRIM(gender)) WHEN 'M' THEN N'M' WHEN 'F' THEN N'F' ELSE N'U' END AS gender,
                   NULLIF(TRIM(city), '') AS city,
                   NULLIF(TRIM(state), '') AS state,
                   NULLIF(TRIM(REPLACE(county, N' County', N'')), '') AS county,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(healthcare_expenses), '')) AS healthcare_expenses,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(healthcare_coverage), '')) AS healthcare_coverage,
                   dwh_fecha_carga
            FROM bronze.cli_patients)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY patient_id ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #p FROM x;

        UPDATE #p SET regla = CASE
            WHEN patient_id IS NULL THEN N'PAC-01 id nulo'
            WHEN rn > 1 THEN N'PAC-02 duplicado'
            WHEN birth_date IS NULL OR birth_date > @vf THEN N'PAC-03 fecha de nacimiento inválida o futura'
            WHEN death_date < birth_date THEN N'PAC-04 defunción anterior al nacimiento' END;

        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, patient_id, CONCAT('nacimiento=', birth_date, ' defuncion=', death_date)
        FROM #p WHERE regla IS NOT NULL;

        INSERT INTO silver.patients (patient_id, birth_date, death_date, marital_status, race, ethnicity, gender,
                                     city, state, county, healthcare_expenses, healthcare_coverage, dwh_lote_id)
        SELECT patient_id, birth_date, death_date, marital_status, race, ethnicity, gender, city, state, county,
               healthcare_expenses, healthcare_coverage, @lote_id
        FROM #p WHERE regla IS NULL;

        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN healthcare_expenses END) FROM #p;
        SELECT @carg = COUNT(*), @s_de = SUM(healthcare_expenses) FROM silver.patients;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 2) ENCUENTROS
        ---------------------------------------------------------------------
        SET @tabla = N'silver.encounters'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#e') IS NOT NULL DROP TABLE #e;
        ;WITH x AS (
            SELECT NULLIF(TRIM(id), '') AS encounter_id,
                   TRY_CONVERT(DATETIME2(0), REPLACE(REPLACE(NULLIF(TRIM([start]), ''), 'T', ' '), 'Z', '')) AS start_ts,
                   TRY_CONVERT(DATETIME2(0), REPLACE(REPLACE(NULLIF(TRIM([stop]), ''), 'T', ' '), 'Z', '')) AS stop_ts,
                   NULLIF(TRIM(patient), '') AS patient_id,
                   NULLIF(TRIM(organization), '') AS organization_id,
                   NULLIF(TRIM(provider), '') AS provider_id,
                   NULLIF(TRIM(payer), '') AS payer_id,
                   LOWER(NULLIF(TRIM(encounterclass), '')) AS encounter_class,
                   NULLIF(TRIM(code), '') AS code,
                   NULLIF(TRIM(description), '') AS description,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(base_encounter_cost), '')) AS base_cost,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(total_claim_cost), '')) AS total_claim_cost,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(payer_coverage), '')) AS payer_coverage,
                   NULLIF(TRIM(reasoncode), '') AS reason_code,
                   NULLIF(TRIM(reasondescription), '') AS reason_desc,
                   dwh_fecha_carga
            FROM bronze.cli_encounters)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY encounter_id ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #e FROM x;

        UPDATE e SET regla = CASE
            WHEN e.encounter_id IS NULL THEN N'ENC-01 id nulo'
            WHEN e.rn > 1 THEN N'ENC-02 duplicado'
            WHEN e.patient_id IS NULL THEN N'ENC-03 paciente nulo'
            WHEN e.start_ts IS NULL OR e.encounter_class IS NULL THEN N'ENC-04 fecha o clase inválida'
            WHEN CAST(e.start_ts AS DATE) < @vi OR CAST(e.start_ts AS DATE) > @vf THEN N'ENC-05 fuera de la ventana de estudio'
            WHEN e.stop_ts < e.start_ts THEN N'ENC-06 fin anterior al inicio'
            WHEN e.base_cost < 0 OR e.total_claim_cost < 0 OR e.payer_coverage < 0 THEN N'ENC-07 costo negativo'
            WHEN NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = e.patient_id) THEN N'ENC-08 paciente huérfano'
            END
        FROM #e e;

        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, encounter_id, CONCAT('inicio=', start_ts, ' costo=', total_claim_cost)
        FROM #e WHERE regla IS NOT NULL;

        INSERT INTO silver.encounters (encounter_id, start_ts, start_date, stop_ts, duration_min, patient_id, organization_id,
               provider_id, payer_id, encounter_class, code, description, base_cost, total_claim_cost, payer_coverage,
               reason_code, reason_desc, dwh_lote_id)
        SELECT encounter_id, start_ts, CAST(start_ts AS DATE), stop_ts, DATEDIFF(MINUTE, start_ts, stop_ts), patient_id,
               organization_id, provider_id, payer_id, encounter_class, code, description, base_cost, total_claim_cost,
               payer_coverage, reason_code, reason_desc, @lote_id
        FROM #e WHERE regla IS NULL;

        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN total_claim_cost END) FROM #e;
        SELECT @carg = COUNT(*), @s_de = SUM(total_claim_cost) FROM silver.encounters;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 3) CONDICIONES (diagnósticos)
        ---------------------------------------------------------------------
        SET @tabla = N'silver.conditions'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#c') IS NOT NULL DROP TABLE #c;
        ;WITH x AS (
            SELECT NULLIF(TRIM(patient), '') AS patient_id,
                   NULLIF(TRIM(encounter), '') AS encounter_id,
                   NULLIF(TRIM(code), '') AS code,
                   NULLIF(TRIM(description), '') AS description,
                   TRY_CONVERT(DATE, NULLIF(TRIM([start]), '')) AS start_date,
                   TRY_CONVERT(DATE, NULLIF(TRIM([stop]), '')) AS stop_date,
                   dwh_fecha_carga
            FROM bronze.cli_conditions),
        y AS (
            -- Posición del último "(" de la descripción: ahí empieza el tipo semántico SNOMED
            SELECT x.*, CASE WHEN RIGHT(description, 1) = ')' AND CHARINDEX('(', description) > 0
                             THEN LEN(description) - CHARINDEX('(', REVERSE(description)) + 1 END AS pos
            FROM x)
        SELECT y.*,
               CASE WHEN pos IS NOT NULL THEN RTRIM(LEFT(description, pos - 1)) ELSE description END AS description_clean,
               CASE WHEN pos IS NOT NULL THEN LOWER(SUBSTRING(description, pos + 1, LEN(description) - pos - 1)) ELSE N'sin tipo' END AS semantic_type,
               ROW_NUMBER() OVER (PARTITION BY patient_id, encounter_id, code, start_date ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #c FROM y;

        UPDATE c SET regla = CASE
            WHEN c.patient_id IS NULL THEN N'CON-01 paciente nulo'
            WHEN c.code IS NULL OR c.description IS NULL THEN N'CON-02 código o descripción nulos'
            WHEN c.start_date IS NULL THEN N'CON-03 fecha inválida'
            WHEN c.start_date < @vi OR c.start_date > @vf THEN N'CON-04 fuera de la ventana de estudio'
            WHEN c.stop_date < c.start_date THEN N'CON-05 fin anterior al inicio'
            WHEN c.rn > 1 THEN N'CON-06 duplicado'
            WHEN NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = c.patient_id) THEN N'CON-07 paciente huérfano'
            END
        FROM #c c;

        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, LEFT(CONCAT(patient_id, '|', code, '|', start_date), 100), LEFT(description, 400)
        FROM #c WHERE regla IS NOT NULL;

        INSERT INTO silver.conditions (patient_id, encounter_id, code, description, description_clean, semantic_type,
                                       start_date, stop_date, dwh_lote_id)
        SELECT patient_id, encounter_id, code, description, description_clean, semantic_type, start_date, stop_date, @lote_id
        FROM #c WHERE regla IS NULL;

        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END) FROM #c;
        SELECT @carg = COUNT(*) FROM silver.conditions;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 4) VACUNAS
        ---------------------------------------------------------------------
        SET @tabla = N'silver.immunizations'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#i') IS NOT NULL DROP TABLE #i;
        ;WITH x AS (
            SELECT NULLIF(TRIM(patient), '') AS patient_id,
                   NULLIF(TRIM(encounter), '') AS encounter_id,
                   NULLIF(TRIM(code), '') AS code,
                   -- se normalizan los espacios dobles para que coincida con el catálogo
                   NULLIF(TRIM(REPLACE(REPLACE(REPLACE(description, N'  ', N' '), N'  ', N' '), N'  ', N' ')), '') AS description,
                   TRY_CONVERT(DATE, LEFT(NULLIF(TRIM([date]), ''), 10)) AS imm_date,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(base_cost), '')) AS base_cost,
                   dwh_fecha_carga
            FROM bronze.cli_immunizations)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY patient_id, encounter_id, code ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #i FROM x;

        UPDATE i SET regla = CASE
            WHEN i.patient_id IS NULL THEN N'IMM-01 paciente nulo'
            WHEN i.code IS NULL OR i.description IS NULL THEN N'IMM-02 código o descripción nulos'
            WHEN i.imm_date IS NULL THEN N'IMM-03 fecha inválida'
            WHEN i.imm_date < @vi OR i.imm_date > @vf THEN N'IMM-04 fuera de la ventana de estudio'
            WHEN i.base_cost < 0 THEN N'IMM-05 costo negativo'
            WHEN i.rn > 1 THEN N'IMM-06 duplicado'
            WHEN NOT EXISTS (SELECT 1 FROM silver.patients p WHERE p.patient_id = i.patient_id) THEN N'IMM-07 paciente huérfano'
            END
        FROM #i i;

        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, LEFT(CONCAT(patient_id, '|', code, '|', imm_date), 100), LEFT(description, 400)
        FROM #i WHERE regla IS NOT NULL;

        INSERT INTO silver.immunizations (patient_id, encounter_id, code, description, imm_date, base_cost, dwh_lote_id)
        SELECT patient_id, encounter_id, code, description, imm_date, base_cost, @lote_id FROM #i WHERE regla IS NULL;

        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN base_cost END) FROM #i;
        SELECT @carg = COUNT(*), @s_de = SUM(base_cost) FROM silver.immunizations;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 5) ORGANIZACIONES
        ---------------------------------------------------------------------
        SET @tabla = N'silver.organizations'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#o') IS NOT NULL DROP TABLE #o;
        ;WITH x AS (
            SELECT NULLIF(TRIM(id), '') AS organization_id,
                   UPPER(NULLIF(TRIM(name), '')) AS name,
                   NULLIF(TRIM(city), '') AS city, UPPER(NULLIF(TRIM(state), '')) AS state,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(revenue), '')) AS revenue,
                   TRY_CONVERT(INT, NULLIF(TRIM(utilization), '')) AS utilization,
                   dwh_fecha_carga
            FROM bronze.adm_organizations)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY organization_id ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #o FROM x;
        UPDATE #o SET regla = CASE WHEN organization_id IS NULL OR name IS NULL THEN N'ADM-01 id o nombre nulo'
                                   WHEN rn > 1 THEN N'ADM-02 duplicado' END;
        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, organization_id, name FROM #o WHERE regla IS NOT NULL;
        INSERT INTO silver.organizations (organization_id, name, city, state, revenue, utilization, dwh_lote_id)
        SELECT organization_id, name, city, state, revenue, utilization, @lote_id FROM #o WHERE regla IS NULL;
        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN revenue END) FROM #o;
        SELECT @carg = COUNT(*), @s_de = SUM(revenue) FROM silver.organizations;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 6) PROFESIONALES
        ---------------------------------------------------------------------
        SET @tabla = N'silver.providers'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#v') IS NOT NULL DROP TABLE #v;
        ;WITH x AS (
            SELECT NULLIF(TRIM(id), '') AS provider_id, NULLIF(TRIM(organization), '') AS organization_id,
                   CASE UPPER(TRIM(gender)) WHEN 'M' THEN N'M' WHEN 'F' THEN N'F' ELSE N'U' END AS gender,
                   COALESCE(UPPER(NULLIF(TRIM(speciality), '')), N'SIN DATO') AS speciality,
                   NULLIF(TRIM(city), '') AS city, UPPER(NULLIF(TRIM(state), '')) AS state,
                   TRY_CONVERT(INT, NULLIF(TRIM(encounters), '')) AS encounters,
                   TRY_CONVERT(INT, NULLIF(TRIM(procedures), '')) AS procedures,
                   dwh_fecha_carga
            FROM bronze.adm_providers)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY provider_id ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #v FROM x;
        UPDATE #v SET regla = CASE WHEN provider_id IS NULL THEN N'ADM-01 id nulo' WHEN rn > 1 THEN N'ADM-02 duplicado' END;
        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, provider_id, speciality FROM #v WHERE regla IS NOT NULL;
        INSERT INTO silver.providers (provider_id, organization_id, gender, speciality, city, state, encounters, procedures, dwh_lote_id)
        SELECT provider_id, organization_id, gender, speciality, city, state, encounters, procedures, @lote_id FROM #v WHERE regla IS NULL;
        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN encounters END) FROM #v;
        SELECT @carg = COUNT(*), @s_de = SUM(encounters) FROM silver.providers;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 7) ASEGURADORAS
        ---------------------------------------------------------------------
        SET @tabla = N'silver.payers'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#y') IS NOT NULL DROP TABLE #y;
        ;WITH x AS (
            SELECT NULLIF(TRIM(id), '') AS payer_id, NULLIF(TRIM(name), '') AS name, UPPER(NULLIF(TRIM(ownership), '')) AS ownership,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(amount_covered), '')) AS amount_covered,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(amount_uncovered), '')) AS amount_uncovered,
                   TRY_CONVERT(DECIMAL(18,2), NULLIF(TRIM(revenue), '')) AS revenue,
                   TRY_CONVERT(INT, NULLIF(TRIM(covered_encounters), '')) AS covered_encounters,
                   TRY_CONVERT(INT, NULLIF(TRIM(uncovered_encounters), '')) AS uncovered_encounters,
                   TRY_CONVERT(INT, NULLIF(TRIM(unique_customers), '')) AS unique_customers,
                   TRY_CONVERT(INT, NULLIF(TRIM(member_months), '')) AS member_months,
                   dwh_fecha_carga
            FROM bronze.adm_payers)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY payer_id ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #y FROM x;
        UPDATE #y SET regla = CASE WHEN payer_id IS NULL OR name IS NULL THEN N'ADM-01 id o nombre nulo' WHEN rn > 1 THEN N'ADM-02 duplicado' END;
        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, payer_id, name FROM #y WHERE regla IS NOT NULL;
        INSERT INTO silver.payers (payer_id, name, ownership, amount_covered, amount_uncovered, revenue, covered_encounters,
                                   uncovered_encounters, unique_customers, member_months, dwh_lote_id)
        SELECT payer_id, name, ownership, amount_covered, amount_uncovered, revenue, covered_encounters,
               uncovered_encounters, unique_customers, member_months, @lote_id FROM #y WHERE regla IS NULL;
        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END),
               @s_or = SUM(CASE WHEN regla IS NULL THEN amount_covered END) FROM #y;
        SELECT @carg = COUNT(*), @s_de = SUM(amount_covered) FROM silver.payers;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg, @s_or, @s_de;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 8) CATÁLOGO DE CONDICIONES (fuente 3)
        ---------------------------------------------------------------------
        SET @tabla = N'silver.cat_condiciones'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#cc') IS NOT NULL DROP TABLE #cc;
        ;WITH x AS (
            SELECT NULLIF(TRIM(descripcion_snomed), '') AS descripcion_snomed,
                   COALESCE(LOWER(NULLIF(TRIM(tipo_semantico), '')), N'sin tipo') AS tipo_semantico,
                   COALESCE(NULLIF(TRIM(categoria), ''), N'Sin clasificar') AS categoria,
                   COALESCE(NULLIF(TRIM(campana_sugerida), ''), N'No aplica') AS campana_sugerida,
                   dwh_fecha_carga
            FROM bronze.ref_cat_condiciones)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY descripcion_snomed ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #cc FROM x;
        UPDATE #cc SET regla = CASE WHEN descripcion_snomed IS NULL THEN N'CAT-01 clave nula' WHEN rn > 1 THEN N'CAT-02 duplicado' END;
        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, LEFT(descripcion_snomed, 100), NULL FROM #cc WHERE regla IS NOT NULL;
        INSERT INTO silver.cat_condiciones (descripcion_snomed, tipo_semantico, categoria, campana_sugerida, dwh_lote_id)
        SELECT descripcion_snomed, tipo_semantico, categoria, campana_sugerida, @lote_id FROM #cc WHERE regla IS NULL;
        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END) FROM #cc;
        SELECT @carg = COUNT(*) FROM silver.cat_condiciones;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        ---------------------------------------------------------------------
        -- 9) CATÁLOGO DE VACUNAS (fuente 3)
        ---------------------------------------------------------------------
        SET @tabla = N'silver.cat_vacunas'; SET @t = SYSDATETIME();
        IF OBJECT_ID('tempdb..#cv') IS NOT NULL DROP TABLE #cv;
        ;WITH x AS (
            SELECT NULLIF(TRIM(REPLACE(REPLACE(REPLACE(descripcion_vacuna, N'  ', N' '), N'  ', N' '), N'  ', N' ')), '') AS descripcion_vacuna,
                   COALESCE(NULLIF(TRIM(enfermedad_objetivo), ''), N'Sin dato') AS enfermedad_objetivo,
                   COALESCE(NULLIF(TRIM(grupo_objetivo), ''), N'Sin dato') AS grupo_objetivo,
                   dwh_fecha_carga
            FROM bronze.ref_cat_vacunas)
        SELECT x.*, ROW_NUMBER() OVER (PARTITION BY descripcion_vacuna ORDER BY dwh_fecha_carga DESC) AS rn,
               CAST(NULL AS NVARCHAR(100)) AS regla
        INTO #cv FROM x;
        UPDATE #cv SET regla = CASE WHEN descripcion_vacuna IS NULL THEN N'CAT-01 clave nula' WHEN rn > 1 THEN N'CAT-02 duplicado' END;
        INSERT INTO ctl.rechazos (lote_id, capa, tabla, regla, clave, detalle)
        SELECT @lote_id, 'silver', @tabla, regla, LEFT(descripcion_vacuna, 100), NULL FROM #cv WHERE regla IS NOT NULL;
        INSERT INTO silver.cat_vacunas (descripcion_vacuna, enfermedad_objetivo, grupo_objetivo, dwh_lote_id)
        SELECT descripcion_vacuna, enfermedad_objetivo, grupo_objetivo, @lote_id FROM #cv WHERE regla IS NULL;
        SELECT @leidas = COUNT(*), @rech = SUM(CASE WHEN regla IS NOT NULL THEN 1 ELSE 0 END) FROM #cv;
        SELECT @carg = COUNT(*) FROM silver.cat_vacunas;
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @t, @leidas, @rech, @carg;
        PRINT '   >> ' + @tabla + ': ' + CAST(@carg AS NVARCHAR(20)) + ' cargadas, ' + CAST(@rech AS NVARCHAR(20)) + ' rechazadas';

        -- Control global: en cada tabla, leídas = cargadas + rechazadas
        IF EXISTS (SELECT 1 FROM ctl.etl_log WHERE lote_id = @lote_id AND capa = 'silver'
                   AND filas_leidas <> filas_cargadas + filas_rechazadas)
            THROW 50001, 'Control de cifras: filas leídas <> cargadas + rechazadas en Plata.', 1;

        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'OK';
        PRINT '================================================';
        PRINT 'Plata cargada en ' + CAST(DATEDIFF(SECOND, @inicio_total, SYSDATETIME()) AS NVARCHAR(10)) + ' segundos';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        SET @msg = LEFT(ERROR_MESSAGE(), 400);
        EXEC ctl.sp_log @lote_id, 'silver', @tabla, @inicio_total, @estado = 'ERROR', @mensaje = @msg;
        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'ERROR';
        PRINT 'ERROR al cargar Plata: ' + @msg;
        THROW;
    END CATCH;
END;
GO
