/*
===============================================================================
DDL: Crear las tablas de la capa Bronce
===============================================================================
Propósito:
    Crea una tabla de Bronce por cada archivo de origen. Bronce guarda los datos
    TAL COMO VIENEN: todas las columnas son texto, sin limpiar ni convertir.
    Los tipos correctos y la limpieza se hacen en Plata.

    Cada tabla tiene tres columnas de auditoría (dwh_*). Para que BULK INSERT
    cargue solo las columnas del archivo, se crea una vista bronze.vw_<tabla>
    con las columnas de origen; el procedimiento de carga inserta por esa vista.

    Fuentes (ver ctl.fuentes):
        cli_*  sistema clínico         (CSV)
        adm_*  sistema administrativo  (CSV)
        ref_*  catálogo de referencia  (Excel, exportado hoja por hoja a CSV)

Script idempotente: se puede ejecutar varias veces.
===============================================================================
*/

USE DW_Salud;
GO

-- Se borran primero las vistas y luego las tablas
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'DROP VIEW bronze.' + QUOTENAME(name) + N';' FROM sys.views WHERE schema_id = SCHEMA_ID('bronze');
SELECT @sql += N'DROP TABLE bronze.' + QUOTENAME(name) + N';' FROM sys.tables WHERE schema_id = SCHEMA_ID('bronze');
EXEC (@sql);
GO

-- ------------------------- Fuente 1: sistema clínico -------------------------
CREATE TABLE bronze.cli_patients (
    id NVARCHAR(50), birthdate NVARCHAR(40), deathdate NVARCHAR(40), marital NVARCHAR(20),
    race NVARCHAR(50), ethnicity NVARCHAR(50), gender NVARCHAR(10), city NVARCHAR(100),
    state NVARCHAR(50), county NVARCHAR(100), healthcare_expenses NVARCHAR(40),
    healthcare_coverage NVARCHAR(40),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.cli_encounters (
    id NVARCHAR(50), [start] NVARCHAR(40), [stop] NVARCHAR(40), patient NVARCHAR(50),
    organization NVARCHAR(50), provider NVARCHAR(50), payer NVARCHAR(50),
    encounterclass NVARCHAR(30), code NVARCHAR(30), description NVARCHAR(500),
    base_encounter_cost NVARCHAR(40), total_claim_cost NVARCHAR(40), payer_coverage NVARCHAR(40),
    reasoncode NVARCHAR(30), reasondescription NVARCHAR(500),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.cli_conditions (
    [start] NVARCHAR(40), [stop] NVARCHAR(40), patient NVARCHAR(50), encounter NVARCHAR(50),
    code NVARCHAR(30), description NVARCHAR(500),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.cli_immunizations (
    [date] NVARCHAR(40), patient NVARCHAR(50), encounter NVARCHAR(50), code NVARCHAR(30),
    description NVARCHAR(500), base_cost NVARCHAR(40),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO

-- --------------------- Fuente 2: sistema administrativo ----------------------
CREATE TABLE bronze.adm_organizations (
    id NVARCHAR(50), name NVARCHAR(300), city NVARCHAR(100), state NVARCHAR(50),
    revenue NVARCHAR(40), utilization NVARCHAR(40),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.adm_providers (
    id NVARCHAR(50), organization NVARCHAR(50), gender NVARCHAR(10), speciality NVARCHAR(100),
    city NVARCHAR(100), state NVARCHAR(50), encounters NVARCHAR(40), procedures NVARCHAR(40),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.adm_payers (
    id NVARCHAR(50), name NVARCHAR(300), ownership NVARCHAR(50), amount_covered NVARCHAR(40),
    amount_uncovered NVARCHAR(40), revenue NVARCHAR(40), covered_encounters NVARCHAR(40),
    uncovered_encounters NVARCHAR(40), unique_customers NVARCHAR(40), member_months NVARCHAR(40),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO

-- ------------------- Fuente 3: catálogo de referencia (Excel) ----------------
CREATE TABLE bronze.ref_cat_condiciones (
    descripcion_snomed NVARCHAR(500), tipo_semantico NVARCHAR(50), categoria NVARCHAR(100),
    campana_sugerida NVARCHAR(300),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO
CREATE TABLE bronze.ref_cat_vacunas (
    descripcion_vacuna NVARCHAR(500), enfermedad_objetivo NVARCHAR(200), grupo_objetivo NVARCHAR(200),
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME(), dwh_lote_id INT NULL, dwh_archivo NVARCHAR(100) NULL
);
GO

-- --------- Vistas de carga: solo las columnas del archivo (sin dwh_*) ---------
DECLARE @v NVARCHAR(MAX) = N'';
SELECT @v += N'EXEC (''CREATE VIEW bronze.vw_' + t.name + N' AS SELECT '
          + (SELECT STRING_AGG(QUOTENAME(c.name), N', ') WITHIN GROUP (ORDER BY c.column_id)
             FROM sys.columns c
             WHERE c.object_id = t.object_id AND c.name NOT LIKE N'dwh[_]%')
          + N' FROM bronze.' + t.name + N''');'
FROM sys.tables t
WHERE t.schema_id = SCHEMA_ID('bronze');
EXEC (@v);
GO
