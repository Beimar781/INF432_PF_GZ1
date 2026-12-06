/*
===============================================================================
DDL: Crear el modelo dimensional (esquema estrella) de la capa Oro
===============================================================================
Propósito:
    Oro es el modelo que consume Power BI y la minería. Son TABLAS FÍSICAS:

    Dimensiones (9): dim_fecha, dim_paciente, dim_grupo_etario, dim_centro,
                     dim_profesional, dim_aseguradora, dim_tipo_encuentro,
                     dim_condicion, dim_vacuna
    Hechos (3):      fact_encuentros   (grano: un encuentro clínico)
                     fact_diagnosticos (grano: un diagnóstico de enfermedad de un paciente)
                     fact_vacunas      (grano: una dosis aplicada)

    Reglas del modelo:
      - Cada dimensión tiene una llave sustituta (SK) entera. La fila -1 es el
        "miembro desconocido": los hechos cuyo atributo no existe apuntan a -1
        en lugar de quedar con NULL.
      - Los hechos tienen llaves foráneas (FK) hacia todas sus dimensiones.
      - dim_fecha se genera (no viene de ningún origen) y cubre 2017-2026.
      - Las dimensiones se cargan con SCD tipo 1 (MERGE: se sobrescribe el
        atributo que cambia; ver gold.load_gold).
      - Índices: en las FK de los hechos y en la clave de negocio de cada dimensión.

Script idempotente: se puede ejecutar varias veces.
===============================================================================
*/

USE DW_Salud;
GO

-- Borrar FK y tablas existentes de Oro
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER TABLE gold.' + QUOTENAME(OBJECT_NAME(parent_object_id)) + N' DROP CONSTRAINT ' + QUOTENAME(name) + N';'
FROM sys.foreign_keys WHERE SCHEMA_NAME(schema_id) = 'gold';
EXEC (@sql);
SET @sql = N'';
SELECT @sql += N'DROP TABLE gold.' + QUOTENAME(name) + N';' FROM sys.tables WHERE schema_id = SCHEMA_ID('gold');
EXEC (@sql);
GO

-- ------------------------------ DIMENSIONES ---------------------------------
CREATE TABLE gold.dim_fecha (
    fecha_key        INT          NOT NULL PRIMARY KEY,      -- yyyymmdd; -1 = desconocida
    fecha            DATE         NOT NULL,
    anio             SMALLINT     NOT NULL,
    trimestre        TINYINT      NOT NULL,
    mes              TINYINT      NOT NULL,
    nombre_mes       NVARCHAR(12) NOT NULL,
    anio_mes         CHAR(7)      NOT NULL,                  -- 'yyyy-mm'
    primer_dia_mes   DATE         NOT NULL,                  -- para series mensuales
    dia              TINYINT      NOT NULL,
    dia_semana       TINYINT      NOT NULL,                  -- 1 = lunes ... 7 = domingo
    nombre_dia       NVARCHAR(12) NOT NULL,
    es_fin_de_semana BIT          NOT NULL
);
GO
CREATE TABLE gold.dim_grupo_etario (
    grupo_etario_sk INT          NOT NULL PRIMARY KEY,
    grupo           NVARCHAR(20) NOT NULL,
    edad_min        INT          NOT NULL,
    edad_max        INT          NOT NULL,
    orden           TINYINT      NOT NULL
);
GO
CREATE TABLE gold.dim_paciente (
    paciente_sk         INT IDENTITY(1,1) PRIMARY KEY,
    paciente_id         NVARCHAR(50)  NOT NULL,              -- clave de negocio
    sexo                NVARCHAR(12)  NOT NULL,
    fecha_nacimiento    DATE          NULL,
    anio_nacimiento     SMALLINT      NULL,
    raza                NVARCHAR(30)  NOT NULL,
    etnia               NVARCHAR(30)  NOT NULL,
    estado_civil        NVARCHAR(20)  NOT NULL,
    condado             NVARCHAR(100) NULL,
    ciudad              NVARCHAR(100) NULL,
    estado              NVARCHAR(50)  NULL,
    esta_fallecido      BIT           NOT NULL,
    fecha_defuncion     DATE          NULL,
    dwh_fecha_carga     DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2     NULL
);
GO
CREATE UNIQUE INDEX ux_dim_paciente_id ON gold.dim_paciente (paciente_id);
GO
CREATE TABLE gold.dim_centro (
    centro_sk INT IDENTITY(1,1) PRIMARY KEY,
    centro_id NVARCHAR(50)  NOT NULL,
    nombre    NVARCHAR(300) NOT NULL,
    ciudad    NVARCHAR(100) NULL,
    estado    NVARCHAR(50)  NULL,
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_centro_id ON gold.dim_centro (centro_id);
GO
CREATE TABLE gold.dim_profesional (
    profesional_sk INT IDENTITY(1,1) PRIMARY KEY,
    profesional_id NVARCHAR(50)  NOT NULL,
    especialidad   NVARCHAR(100) NOT NULL,
    sexo           NVARCHAR(12)  NOT NULL,
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_profesional_id ON gold.dim_profesional (profesional_id);
GO
CREATE TABLE gold.dim_aseguradora (
    aseguradora_sk INT IDENTITY(1,1) PRIMARY KEY,
    aseguradora_id NVARCHAR(50)  NOT NULL,
    nombre         NVARCHAR(300) NOT NULL,
    tipo           NVARCHAR(50)  NOT NULL,                   -- GOVERNMENT / PRIVATE / NO_INSURANCE
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_aseguradora_id ON gold.dim_aseguradora (aseguradora_id);
GO
CREATE TABLE gold.dim_tipo_encuentro (
    tipo_encuentro_sk INT IDENTITY(1,1) PRIMARY KEY,
    clase             NVARCHAR(30)  NOT NULL,                -- valor original (inglés)
    descripcion       NVARCHAR(60)  NOT NULL,                -- etiqueta en español
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_tipo_encuentro ON gold.dim_tipo_encuentro (clase);
GO
CREATE TABLE gold.dim_condicion (
    condicion_sk       INT IDENTITY(1,1) PRIMARY KEY,
    descripcion_snomed NVARCHAR(400) NOT NULL,               -- clave de negocio (texto SNOMED completo)
    codigo_snomed      NVARCHAR(30)  NULL,
    enfermedad         NVARCHAR(400) NOT NULL,               -- sin el sufijo "(disorder)"
    tipo_semantico     NVARCHAR(50)  NOT NULL,
    categoria          NVARCHAR(100) NOT NULL,               -- clasificación para campañas (fuente 3)
    campana_sugerida   NVARCHAR(300) NOT NULL,
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_condicion ON gold.dim_condicion (descripcion_snomed);
GO
CREATE TABLE gold.dim_vacuna (
    vacuna_sk           INT IDENTITY(1,1) PRIMARY KEY,
    descripcion_vacuna  NVARCHAR(400) NOT NULL,
    codigo_cvx          NVARCHAR(30)  NULL,
    enfermedad_objetivo NVARCHAR(200) NOT NULL,
    grupo_objetivo      NVARCHAR(200) NOT NULL,
    dwh_fecha_carga     DATETIME2 NOT NULL DEFAULT SYSDATETIME(),
    dwh_fecha_actualiza DATETIME2 NULL
);
GO
CREATE UNIQUE INDEX ux_dim_vacuna ON gold.dim_vacuna (descripcion_vacuna);
GO

-- Miembro desconocido (-1) en cada dimensión
INSERT INTO gold.dim_fecha VALUES (-1, '1900-01-01', 1900, 1, 1, N'Sin dato', '1900-01', '1900-01-01', 1, 1, N'Sin dato', 0);
INSERT INTO gold.dim_grupo_etario VALUES (-1, N'Sin dato', -1, -1, 99);

SET IDENTITY_INSERT gold.dim_paciente ON;
INSERT INTO gold.dim_paciente (paciente_sk, paciente_id, sexo, raza, etnia, estado_civil, esta_fallecido)
VALUES (-1, N'-1', N'Sin dato', N'Sin dato', N'Sin dato', N'Sin dato', 0);
SET IDENTITY_INSERT gold.dim_paciente OFF;
SET IDENTITY_INSERT gold.dim_centro ON;
INSERT INTO gold.dim_centro (centro_sk, centro_id, nombre) VALUES (-1, N'-1', N'Sin dato');
SET IDENTITY_INSERT gold.dim_centro OFF;
SET IDENTITY_INSERT gold.dim_profesional ON;
INSERT INTO gold.dim_profesional (profesional_sk, profesional_id, especialidad, sexo) VALUES (-1, N'-1', N'Sin dato', N'Sin dato');
SET IDENTITY_INSERT gold.dim_profesional OFF;
SET IDENTITY_INSERT gold.dim_aseguradora ON;
INSERT INTO gold.dim_aseguradora (aseguradora_sk, aseguradora_id, nombre, tipo) VALUES (-1, N'-1', N'Sin dato', N'Sin dato');
SET IDENTITY_INSERT gold.dim_aseguradora OFF;
SET IDENTITY_INSERT gold.dim_tipo_encuentro ON;
INSERT INTO gold.dim_tipo_encuentro (tipo_encuentro_sk, clase, descripcion) VALUES (-1, N'-1', N'Sin dato');
SET IDENTITY_INSERT gold.dim_tipo_encuentro OFF;
SET IDENTITY_INSERT gold.dim_condicion ON;
INSERT INTO gold.dim_condicion (condicion_sk, descripcion_snomed, enfermedad, tipo_semantico, categoria, campana_sugerida)
VALUES (-1, N'-1', N'Sin dato', N'Sin dato', N'Sin dato', N'Sin dato');
SET IDENTITY_INSERT gold.dim_condicion OFF;
SET IDENTITY_INSERT gold.dim_vacuna ON;
INSERT INTO gold.dim_vacuna (vacuna_sk, descripcion_vacuna, enfermedad_objetivo, grupo_objetivo) VALUES (-1, N'-1', N'Sin dato', N'Sin dato');
SET IDENTITY_INSERT gold.dim_vacuna OFF;
GO

-- Grupos de edad (se cargan una sola vez; son fijos)
INSERT INTO gold.dim_grupo_etario (grupo_etario_sk, grupo, edad_min, edad_max, orden) VALUES
 (1, N'0-4 años',    0,   4, 1),
 (2, N'5-14 años',   5,  14, 2),
 (3, N'15-24 años', 15,  24, 3),
 (4, N'25-44 años', 25,  44, 4),
 (5, N'45-64 años', 45,  64, 5),
 (6, N'65+ años',   65, 200, 6);
GO

-- ------------------------------- HECHOS -------------------------------------
CREATE TABLE gold.fact_encuentros (
    encuentro_sk      BIGINT IDENTITY(1,1) PRIMARY KEY,
    fecha_key         INT NOT NULL REFERENCES gold.dim_fecha (fecha_key),
    paciente_sk       INT NOT NULL REFERENCES gold.dim_paciente (paciente_sk),
    grupo_etario_sk   INT NOT NULL REFERENCES gold.dim_grupo_etario (grupo_etario_sk),
    centro_sk         INT NOT NULL REFERENCES gold.dim_centro (centro_sk),
    profesional_sk    INT NOT NULL REFERENCES gold.dim_profesional (profesional_sk),
    aseguradora_sk    INT NOT NULL REFERENCES gold.dim_aseguradora (aseguradora_sk),
    tipo_encuentro_sk INT NOT NULL REFERENCES gold.dim_tipo_encuentro (tipo_encuentro_sk),
    encuentro_id      NVARCHAR(50)  NOT NULL,               -- dimensión degenerada
    edad_anios        SMALLINT      NULL,
    duracion_min      INT           NULL,
    costo_base        DECIMAL(18,2) NULL,
    costo_total       DECIMAL(18,2) NULL,
    cobertura_aseguradora DECIMAL(18,2) NULL,
    pago_paciente     DECIMAL(18,2) NULL,                   -- costo_total - cobertura
    cantidad          TINYINT       NOT NULL DEFAULT 1,
    dwh_fecha_carga   DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE INDEX ix_fenc_fecha    ON gold.fact_encuentros (fecha_key);
CREATE INDEX ix_fenc_paciente ON gold.fact_encuentros (paciente_sk);
CREATE INDEX ix_fenc_centro   ON gold.fact_encuentros (centro_sk);
CREATE INDEX ix_fenc_tipo     ON gold.fact_encuentros (tipo_encuentro_sk);
GO
CREATE TABLE gold.fact_diagnosticos (
    diagnostico_sk  BIGINT IDENTITY(1,1) PRIMARY KEY,
    fecha_key       INT NOT NULL REFERENCES gold.dim_fecha (fecha_key),          -- fecha de inicio
    paciente_sk     INT NOT NULL REFERENCES gold.dim_paciente (paciente_sk),
    grupo_etario_sk INT NOT NULL REFERENCES gold.dim_grupo_etario (grupo_etario_sk),
    centro_sk       INT NOT NULL REFERENCES gold.dim_centro (centro_sk),
    condicion_sk    INT NOT NULL REFERENCES gold.dim_condicion (condicion_sk),
    encuentro_id    NVARCHAR(50)  NULL,
    edad_anios      SMALLINT      NULL,
    duracion_dias   INT           NULL,                      -- NULL si sigue activa
    esta_activa     BIT           NOT NULL,                  -- sin fecha de fin
    cantidad        TINYINT       NOT NULL DEFAULT 1,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE INDEX ix_fdiag_fecha    ON gold.fact_diagnosticos (fecha_key);
CREATE INDEX ix_fdiag_paciente ON gold.fact_diagnosticos (paciente_sk);
CREATE INDEX ix_fdiag_condicion ON gold.fact_diagnosticos (condicion_sk);
GO
CREATE TABLE gold.fact_vacunas (
    vacunacion_sk   BIGINT IDENTITY(1,1) PRIMARY KEY,
    fecha_key       INT NOT NULL REFERENCES gold.dim_fecha (fecha_key),
    paciente_sk     INT NOT NULL REFERENCES gold.dim_paciente (paciente_sk),
    grupo_etario_sk INT NOT NULL REFERENCES gold.dim_grupo_etario (grupo_etario_sk),
    centro_sk       INT NOT NULL REFERENCES gold.dim_centro (centro_sk),
    vacuna_sk       INT NOT NULL REFERENCES gold.dim_vacuna (vacuna_sk),
    encuentro_id    NVARCHAR(50)  NULL,
    edad_anios      SMALLINT      NULL,
    costo           DECIMAL(18,2) NULL,
    cantidad        TINYINT       NOT NULL DEFAULT 1,
    dwh_fecha_carga DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE INDEX ix_fvac_fecha    ON gold.fact_vacunas (fecha_key);
CREATE INDEX ix_fvac_paciente ON gold.fact_vacunas (paciente_sk);
CREATE INDEX ix_fvac_vacuna   ON gold.fact_vacunas (vacuna_sk);
GO
