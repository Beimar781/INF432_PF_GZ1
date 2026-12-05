/*
===============================================================================
Esquema de control (ctl): configuración, lotes, bitácora ETL y rechazos
===============================================================================
Propósito:
    - ctl.config   : parámetros del proyecto (ruta de los archivos, ventana de estudio)
    - ctl.fuentes  : lista de archivos que carga Bronce (se llena en 03_ctl_fuentes.sql)
    - ctl.lote     : cada ejecución de una carga (Bronce, Plata, Oro o completa)
    - ctl.etl_log  : bitácora ETL: una fila por objeto cargado, con cifras de control
    - ctl.rechazos : filas inválidas que Plata/Oro no aceptan, con la regla que incumplen
    - Procedimientos auxiliares para abrir/cerrar lotes y escribir la bitácora

Script idempotente: se puede ejecutar varias veces.
===============================================================================
*/

USE DW_Salud;
GO

-- -----------------------------------------------------------------------------
-- Tablas
-- -----------------------------------------------------------------------------
IF OBJECT_ID('ctl.config', 'U') IS NOT NULL DROP TABLE ctl.config;
GO
CREATE TABLE ctl.config (
    clave NVARCHAR(50)  NOT NULL PRIMARY KEY,
    valor NVARCHAR(400) NOT NULL
);
GO
-- ruta_datos: carpeta que SQL Server puede leer (con \ al final).
-- ventana_*  : período de estudio que se aplica en la capa Plata.
INSERT INTO ctl.config (clave, valor) VALUES
    ('ruta_datos',     N'C:\sql\dwh_salud\data\'),
    ('ventana_inicio', N'2017-01-01'),
    ('ventana_fin',    N'2026-11-30');
GO

IF OBJECT_ID('ctl.fuentes', 'U') IS NOT NULL DROP TABLE ctl.fuentes;
GO
CREATE TABLE ctl.fuentes (
    fuente        NVARCHAR(30)  NOT NULL,   -- clinico | administrativo | referencia
    archivo       NVARCHAR(100) NOT NULL PRIMARY KEY,
    tabla_destino NVARCHAR(100) NOT NULL,   -- tabla de Bronce
    orden         INT           NOT NULL    -- orden de carga de las partes de una tabla
);
GO

IF OBJECT_ID('ctl.etl_log', 'U') IS NOT NULL DROP TABLE ctl.etl_log;
IF OBJECT_ID('ctl.rechazos', 'U') IS NOT NULL DROP TABLE ctl.rechazos;
IF OBJECT_ID('ctl.lote', 'U') IS NOT NULL DROP TABLE ctl.lote;
GO

CREATE TABLE ctl.lote (
    lote_id INT IDENTITY(1,1) PRIMARY KEY,
    tipo    NVARCHAR(30) NOT NULL,          -- bronze | silver | gold | completa
    inicio  DATETIME2    NOT NULL DEFAULT SYSDATETIME(),
    fin     DATETIME2    NULL,
    estado  NVARCHAR(20) NOT NULL DEFAULT 'EN CURSO'   -- EN CURSO | OK | ERROR
);
GO

CREATE TABLE ctl.etl_log (
    log_id           INT IDENTITY(1,1) PRIMARY KEY,
    lote_id          INT           NOT NULL REFERENCES ctl.lote (lote_id),
    capa             NVARCHAR(10)  NOT NULL,
    objeto           NVARCHAR(100) NOT NULL,   -- tabla cargada
    inicio           DATETIME2     NOT NULL,
    fin              DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    filas_leidas     BIGINT        NULL,
    filas_rechazadas BIGINT        NULL,
    filas_cargadas   BIGINT        NULL,
    suma_origen      DECIMAL(18,2) NULL,       -- control de montos (origen)
    suma_destino     DECIMAL(18,2) NULL,       -- control de montos (destino)
    diferencia       AS (suma_origen - suma_destino),
    estado           NVARCHAR(20)  NOT NULL,   -- OK | ERROR
    mensaje          NVARCHAR(400) NULL
);
GO

CREATE TABLE ctl.rechazos (
    rechazo_id INT IDENTITY(1,1) PRIMARY KEY,
    lote_id    INT            NOT NULL REFERENCES ctl.lote (lote_id),
    capa       NVARCHAR(10)   NOT NULL,
    tabla      NVARCHAR(100)  NOT NULL,
    regla      NVARCHAR(100)  NOT NULL,        -- regla de calidad incumplida
    clave      NVARCHAR(100)  NULL,            -- clave de negocio de la fila rechazada
    detalle    NVARCHAR(400)  NULL,
    fecha      DATETIME2      NOT NULL DEFAULT SYSDATETIME()
);
GO

-- -----------------------------------------------------------------------------
-- Procedimientos auxiliares
-- -----------------------------------------------------------------------------
CREATE OR ALTER PROCEDURE ctl.sp_iniciar_lote
    @tipo    NVARCHAR(30),
    @lote_id INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO ctl.lote (tipo) VALUES (@tipo);
    SET @lote_id = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE ctl.sp_cerrar_lote
    @lote_id INT,
    @estado  NVARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE ctl.lote SET fin = SYSDATETIME(), estado = @estado WHERE lote_id = @lote_id;
END;
GO

CREATE OR ALTER PROCEDURE ctl.sp_log
    @lote_id          INT,
    @capa             NVARCHAR(10),
    @objeto           NVARCHAR(100),
    @inicio           DATETIME2,
    @filas_leidas     BIGINT        = NULL,
    @filas_rechazadas BIGINT        = NULL,
    @filas_cargadas   BIGINT        = NULL,
    @suma_origen      DECIMAL(18,2) = NULL,
    @suma_destino     DECIMAL(18,2) = NULL,
    @estado           NVARCHAR(20)  = 'OK',
    @mensaje          NVARCHAR(400) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO ctl.etl_log (lote_id, capa, objeto, inicio, filas_leidas, filas_rechazadas,
                             filas_cargadas, suma_origen, suma_destino, estado, mensaje)
    VALUES (@lote_id, @capa, @objeto, @inicio, @filas_leidas, @filas_rechazadas,
            @filas_cargadas, @suma_origen, @suma_destino, @estado, @mensaje);
END;
GO
