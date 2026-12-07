/*
===============================================================================
Carga completa del data warehouse: Bronce -> Plata -> Oro
===============================================================================
Reconstruye todo en una base vacía ejecutando los scripts en orden.

Requisitos:
  - Modo SQLCMD activado (SSMS: menú Consulta > Modo SQLCMD), o ejecutar con la
    herramienta sqlcmd. Abrir este archivo desde la carpeta sql/.
  - Los archivos de data/processed copiados a C:\sql\dwh_salud\data\
    (ver README.md, paso 1).

La minería y Power BI se ejecutan aparte (ver README.md, pasos 4 y 5).
===============================================================================
*/

:r 00_base_y_esquemas\01_crear_base.sql
:r 00_base_y_esquemas\02_control.sql
:r 00_base_y_esquemas\03_ctl_fuentes.sql
:r 01_bronze\01_ddl_bronze.sql
:r 01_bronze\02_proc_load_bronze.sql

EXEC bronze.load_bronze;
GO

:r 01_bronze\03_validar_bronze.sql

:r 02_silver\01_ddl_silver.sql
:r 02_silver\02_proc_load_silver.sql

EXEC silver.load_silver;
GO

:r 02_silver\03_validar_silver.sql

:r 03_gold\01_ddl_gold.sql
:r 03_gold\02_proc_load_gold.sql

EXEC gold.load_gold;
GO

:r 03_gold\03_validar_gold.sql
