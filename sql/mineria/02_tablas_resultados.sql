/*
===============================================================================
DDL: Tablas de RESULTADOS de minería en la capa Oro
===============================================================================
Propósito:
    Los notebooks (mineria/) guardan sus resultados en CSV (mineria/resultados/). Estas tablas los
    reciben en Oro, de modo que Power BI lea todo desde un solo lugar (Oro).
    Las tablas por paciente tienen FK a gold.dim_paciente. mineria_pronostico NO tiene FK a dim_fecha
    porque el pronóstico llega hasta 2027 y dim_fecha cubre 2017-2026.

Script idempotente.
===============================================================================
*/

USE DW_Salud;
GO

IF OBJECT_ID('gold.mineria_pronostico', 'U') IS NOT NULL DROP TABLE gold.mineria_pronostico;
GO
IF OBJECT_ID('gold.mineria_metricas_series', 'U') IS NOT NULL DROP TABLE gold.mineria_metricas_series;
GO
IF OBJECT_ID('gold.mineria_ljung_box', 'U') IS NOT NULL DROP TABLE gold.mineria_ljung_box;
GO
IF OBJECT_ID('gold.mineria_metricas_clasificacion', 'U') IS NOT NULL DROP TABLE gold.mineria_metricas_clasificacion;
GO
IF OBJECT_ID('gold.mineria_metricas_clustering', 'U') IS NOT NULL DROP TABLE gold.mineria_metricas_clustering;
GO
IF OBJECT_ID('gold.mineria_perfil_segmento', 'U') IS NOT NULL DROP TABLE gold.mineria_perfil_segmento;
GO
IF OBJECT_ID('gold.mineria_riesgo_paciente', 'U') IS NOT NULL DROP TABLE gold.mineria_riesgo_paciente;
GO
IF OBJECT_ID('gold.mineria_segmento_paciente', 'U') IS NOT NULL DROP TABLE gold.mineria_segmento_paciente;
GO
CREATE TABLE gold.mineria_pronostico (
    modelo NVARCHAR(30) NOT NULL,
    fecha DATE NOT NULL,
    tipo NVARCHAR(20) NOT NULL,
    yhat DECIMAL(12,1) NULL,
    yhat_lower DECIMAL(12,1) NULL,
    yhat_upper DECIMAL(12,1) NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_metricas_series (
    serie NVARCHAR(50) NOT NULL,
    modelo NVARCHAR(30) NOT NULL,
    evaluacion NVARCHAR(30) NOT NULL,
    mae DECIMAL(12,2) NULL,
    rmse DECIMAL(12,2) NULL,
    mape DECIMAL(12,2) NULL,
    detalle NVARCHAR(100) NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_ljung_box (
    modelo NVARCHAR(30) NOT NULL,
    lags INT NOT NULL,
    estadistico DECIMAL(12,2) NULL,
    p_valor DECIMAL(8,4) NULL,
    lectura NVARCHAR(60) NOT NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_metricas_clasificacion (
    modelo NVARCHAR(200) NOT NULL,
    auc DECIMAL(8,4) NULL,
    ap DECIMAL(8,4) NULL,
    captura_20pct DECIMAL(8,4) NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_metricas_clustering (
    k INT NOT NULL,
    silueta DECIMAL(8,4) NULL,
    ari_minimo DECIMAL(8,4) NULL,
    pacientes INT NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_perfil_segmento (
    cluster TINYINT NOT NULL,
    segmento NVARCHAR(100) NOT NULL,
    accion_sugerida NVARCHAR(300) NOT NULL,
    edad_mediana DECIMAL(8,1) NULL,
    encuentros_mediana DECIMAL(10,1) NULL,
    costo_mediano DECIMAL(18,2) NULL,
    urgencias_mediana DECIMAL(10,1) NULL,
    preventivos_mediana DECIMAL(10,1) NULL,
    vacunas_mediana DECIMAL(10,1) NULL,
    diagnosticos_mediana DECIMAL(10,1) NULL,
    dx_activos_mediana DECIMAL(10,1) NULL,
    categorias_mediana DECIMAL(10,1) NULL,
    pacientes INT NULL,
    pct_mujeres DECIMAL(6,1) NULL,
    pct_fallecidos DECIMAL(6,1) NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_riesgo_paciente (
    paciente_sk INT NOT NULL PRIMARY KEY REFERENCES gold.dim_paciente (paciente_sk),
    prob_riesgo DECIMAL(6,4) NOT NULL,
    nivel_riesgo NVARCHAR(10) NOT NULL,
    real_2022_2026 BIT NOT NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
CREATE TABLE gold.mineria_segmento_paciente (
    paciente_sk INT NOT NULL PRIMARY KEY REFERENCES gold.dim_paciente (paciente_sk),
    cluster TINYINT NOT NULL,
    segmento NVARCHAR(100) NOT NULL,
    accion_sugerida NVARCHAR(300) NOT NULL,
    dwh_fecha_carga DATETIME2 NOT NULL DEFAULT SYSDATETIME()
);
GO
