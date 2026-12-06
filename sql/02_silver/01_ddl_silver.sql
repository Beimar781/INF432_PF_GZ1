/*
===============================================================================
DDL: Crear las tablas de la capa Plata
===============================================================================
Propósito:
    Plata guarda los datos LIMPIOS y TIPADOS: fechas como DATE/DATETIME2,
    montos como DECIMAL, textos recortados y estandarizados. Las filas que no
    cumplen las reglas de calidad NO entran: se registran en ctl.rechazos.

    No se definen llaves foráneas en Plata para poder vaciar las tablas con
    TRUNCATE en cada carga; la integridad referencial se verifica con la regla
    "paciente huérfano" y se impone físicamente en Oro.

Script idempotente: se puede ejecutar varias veces.
===============================================================================
*/

USE DW_Salud;
GO

DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'DROP TABLE silver.' + QUOTENAME(name) + N';' FROM sys.tables WHERE schema_id = SCHEMA_ID('silver');
EXEC (@sql);
GO

CREATE TABLE silver.patients (
    patient_id          NVARCHAR(50)  NOT NULL PRIMARY KEY,
    birth_date          DATE          NOT NULL,
    death_date          DATE          NULL,
    marital_status      NVARCHAR(20)  NOT NULL,   -- Casado/a | Soltero/a | Sin dato
    race                NVARCHAR(30)  NOT NULL,
    ethnicity           NVARCHAR(30)  NOT NULL,
    gender              NCHAR(1)      NOT NULL,   -- M | F | U (sin dato)
    city                NVARCHAR(100) NULL,
    state               NVARCHAR(50)  NULL,
    county              NVARCHAR(100) NULL,       -- sin el sufijo " County"
    healthcare_expenses DECIMAL(18,2) NULL,
    healthcare_coverage DECIMAL(18,2) NULL,
    dwh_fecha_carga     DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id         INT           NULL
);
GO
CREATE TABLE silver.encounters (
    encounter_id     NVARCHAR(50)  NOT NULL PRIMARY KEY,
    start_ts         DATETIME2(0)  NOT NULL,
    start_date       DATE          NOT NULL,
    stop_ts          DATETIME2(0)  NULL,
    duration_min     INT           NULL,
    patient_id       NVARCHAR(50)  NOT NULL,
    organization_id  NVARCHAR(50)  NULL,
    provider_id      NVARCHAR(50)  NULL,
    payer_id         NVARCHAR(50)  NULL,
    encounter_class  NVARCHAR(30)  NOT NULL,      -- minúsculas
    code             NVARCHAR(30)  NULL,
    description      NVARCHAR(500) NULL,
    base_cost        DECIMAL(18,2) NULL,
    total_claim_cost DECIMAL(18,2) NULL,
    payer_coverage   DECIMAL(18,2) NULL,
    reason_code      NVARCHAR(30)  NULL,
    reason_desc      NVARCHAR(500) NULL,
    dwh_fecha_carga  DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id      INT           NULL
);
GO
CREATE INDEX ix_silver_enc_patient ON silver.encounters (patient_id);
GO
CREATE TABLE silver.conditions (
    patient_id      NVARCHAR(50)  NOT NULL,
    encounter_id    NVARCHAR(50)  NULL,
    code            NVARCHAR(30)  NOT NULL,
    description     NVARCHAR(500) NOT NULL,       -- original
    description_clean NVARCHAR(500) NOT NULL,     -- sin el sufijo semántico
    semantic_type   NVARCHAR(50)  NOT NULL,       -- disorder | finding | situation | ...
    start_date      DATE          NOT NULL,
    stop_date       DATE          NULL,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id     INT           NULL
);
GO
CREATE INDEX ix_silver_cond_patient ON silver.conditions (patient_id);
GO
CREATE TABLE silver.immunizations (
    patient_id      NVARCHAR(50)  NOT NULL,
    encounter_id    NVARCHAR(50)  NULL,
    code            NVARCHAR(30)  NOT NULL,
    description     NVARCHAR(500) NOT NULL,       -- espacios dobles normalizados
    imm_date        DATE          NOT NULL,
    base_cost       DECIMAL(18,2) NULL,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id     INT           NULL
);
GO
CREATE INDEX ix_silver_imm_patient ON silver.immunizations (patient_id);
GO
CREATE TABLE silver.organizations (
    organization_id NVARCHAR(50)  NOT NULL PRIMARY KEY,
    name            NVARCHAR(300) NOT NULL,       -- MAYÚSCULAS
    city            NVARCHAR(100) NULL,
    state           NVARCHAR(50)  NULL,
    revenue         DECIMAL(18,2) NULL,
    utilization     INT           NULL,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id     INT           NULL
);
GO
CREATE TABLE silver.providers (
    provider_id     NVARCHAR(50)  NOT NULL PRIMARY KEY,
    organization_id NVARCHAR(50)  NULL,
    gender          NCHAR(1)      NOT NULL,
    speciality      NVARCHAR(100) NOT NULL,
    city            NVARCHAR(100) NULL,
    state           NVARCHAR(50)  NULL,
    encounters      INT           NULL,
    procedures      INT           NULL,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id     INT           NULL
);
GO
CREATE TABLE silver.payers (
    payer_id         NVARCHAR(50)  NOT NULL PRIMARY KEY,
    name             NVARCHAR(300) NOT NULL,
    ownership        NVARCHAR(50)  NULL,
    amount_covered   DECIMAL(18,2) NULL,
    amount_uncovered DECIMAL(18,2) NULL,
    revenue          DECIMAL(18,2) NULL,
    covered_encounters   INT NULL,
    uncovered_encounters INT NULL,
    unique_customers     INT NULL,
    member_months        INT NULL,
    dwh_fecha_carga  DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id      INT           NULL
);
GO
CREATE TABLE silver.cat_condiciones (
    descripcion_snomed NVARCHAR(500) NOT NULL PRIMARY KEY,
    tipo_semantico     NVARCHAR(50)  NOT NULL,
    categoria          NVARCHAR(100) NOT NULL,
    campana_sugerida   NVARCHAR(300) NOT NULL,
    dwh_fecha_carga    DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id        INT           NULL
);
GO
CREATE TABLE silver.cat_vacunas (
    descripcion_vacuna  NVARCHAR(500) NOT NULL PRIMARY KEY,
    enfermedad_objetivo NVARCHAR(200) NOT NULL,
    grupo_objetivo      NVARCHAR(200) NOT NULL,
    dwh_fecha_carga     DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_lote_id         INT           NULL
);
GO
