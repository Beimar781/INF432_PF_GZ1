/*
===============================================================================
Crear la base de datos y los esquemas
===============================================================================
Proyecto : INF432 Proyecto Final - Grupo Z1 (data warehouse de salud)
Propósito: Crea la base DW_Salud con un esquema por capa y uno para el control
           de las cargas:
              bronze : datos crudos, tal como vienen de las fuentes
              silver : datos limpios, tipados y estandarizados
              gold   : modelo estrella para análisis, minería y Power BI
              ctl    : control (configuración, lotes, bitácora ETL, rechazos)

ATENCIÓN : Si la base DW_Salud ya existe, SE ELIMINA y se vuelve a crear.
           No ejecutar sobre una base con trabajo que se quiera conservar.
===============================================================================
*/

USE master;
GO

IF DB_ID('DW_Salud') IS NOT NULL
BEGIN
    ALTER DATABASE DW_Salud SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE DW_Salud;
END;
GO

CREATE DATABASE DW_Salud;
GO

USE DW_Salud;
GO

CREATE SCHEMA bronze;
GO
CREATE SCHEMA silver;
GO
CREATE SCHEMA gold;
GO
CREATE SCHEMA ctl;
GO
