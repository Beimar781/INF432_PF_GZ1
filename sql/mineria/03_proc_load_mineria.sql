/*
===============================================================================
Procedimiento almacenado: gold.load_mineria  (CSV de resultados -> Oro)
===============================================================================
Propósito:
    Carga en Oro los resultados que dejan los notebooks de minería (carpeta
    mineria/resultados/, copiada a la ruta 'ruta_resultados' de ctl.config).
    Es re-ejecutable: vacía cada tabla antes de cargar.
    Control: filas del CSV = filas cargadas + filas sin paciente en Oro (deben ser 0).

Uso:
    EXEC gold.load_mineria;
===============================================================================
*/

USE DW_Salud;
GO

IF NOT EXISTS (SELECT 1 FROM ctl.config WHERE clave = 'ruta_resultados')
    INSERT INTO ctl.config (clave, valor) VALUES ('ruta_resultados', 'C:\sql\dwh_salud\resultados\');
GO

CREATE OR ALTER PROCEDURE gold.load_mineria
    @lote_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @propio BIT = 0, @ruta NVARCHAR(400) = (SELECT valor FROM ctl.config WHERE clave = 'ruta_resultados'),
            @sql NVARCHAR(MAX), @t DATETIME2, @objeto NVARCHAR(100) = N'', @leidas BIGINT, @carg BIGINT, @msg NVARCHAR(400),
            @inicio_total DATETIME2 = SYSDATETIME();

    IF @lote_id IS NULL
    BEGIN
        EXEC ctl.sp_iniciar_lote @tipo = 'gold', @lote_id = @lote_id OUTPUT;
        SET @propio = 1;
    END;

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Cargando resultados de minería en Oro';
        PRINT '================================================';
        ------ mineria_pronostico
        SET @objeto = N'gold.mineria_pronostico'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_pronostico;
        IF OBJECT_ID('tempdb..#s1') IS NOT NULL DROP TABLE #s1;
        CREATE TABLE #s1 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500), c5 NVARCHAR(500), c6 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s1 FROM ' + QUOTENAME(@ruta + N'pronostico_encuentros.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s1 SET c6 = REPLACE(c6, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s1;
        INSERT INTO gold.mineria_pronostico (modelo, fecha, tipo, yhat, yhat_lower, yhat_upper)
        SELECT c1, TRY_CONVERT(DATE,c2), c6, TRY_CONVERT(DECIMAL(12,1),c3), TRY_CONVERT(DECIMAL(12,1),NULLIF(c4,'')), TRY_CONVERT(DECIMAL(12,1),NULLIF(c5,''))
        FROM #s1;
        SELECT @carg = COUNT(*) FROM gold.mineria_pronostico;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_metricas_series
        SET @objeto = N'gold.mineria_metricas_series'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_metricas_series;
        IF OBJECT_ID('tempdb..#s2') IS NOT NULL DROP TABLE #s2;
        CREATE TABLE #s2 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500), c5 NVARCHAR(500), c6 NVARCHAR(500), c7 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s2 FROM ' + QUOTENAME(@ruta + N'metricas_series.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s2 SET c7 = REPLACE(c7, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s2;
        INSERT INTO gold.mineria_metricas_series (serie, modelo, evaluacion, mae, rmse, mape, detalle)
        SELECT c6, c1, c5, TRY_CONVERT(DECIMAL(12,2),c2), TRY_CONVERT(DECIMAL(12,2),c3), TRY_CONVERT(DECIMAL(12,2),c4), NULLIF(c7,'')
        FROM #s2;
        SELECT @carg = COUNT(*) FROM gold.mineria_metricas_series;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_ljung_box
        SET @objeto = N'gold.mineria_ljung_box'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_ljung_box;
        IF OBJECT_ID('tempdb..#s3') IS NOT NULL DROP TABLE #s3;
        CREATE TABLE #s3 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500), c5 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s3 FROM ' + QUOTENAME(@ruta + N'ljung_box.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s3 SET c5 = REPLACE(c5, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s3;
        INSERT INTO gold.mineria_ljung_box (modelo, lags, estadistico, p_valor, lectura)
        SELECT c1, TRY_CONVERT(INT,c2), TRY_CONVERT(DECIMAL(12,2),c3), TRY_CONVERT(DECIMAL(8,4),c4), c5
        FROM #s3;
        SELECT @carg = COUNT(*) FROM gold.mineria_ljung_box;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_metricas_clasificacion
        SET @objeto = N'gold.mineria_metricas_clasificacion'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_metricas_clasificacion;
        IF OBJECT_ID('tempdb..#s4') IS NOT NULL DROP TABLE #s4;
        CREATE TABLE #s4 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s4 FROM ' + QUOTENAME(@ruta + N'metricas_clasificacion.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s4 SET c4 = REPLACE(c4, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s4;
        INSERT INTO gold.mineria_metricas_clasificacion (modelo, auc, ap, captura_20pct)
        SELECT c1, TRY_CONVERT(DECIMAL(8,4),c2), TRY_CONVERT(DECIMAL(8,4),c3), TRY_CONVERT(DECIMAL(8,4),c4)
        FROM #s4;
        SELECT @carg = COUNT(*) FROM gold.mineria_metricas_clasificacion;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_metricas_clustering
        SET @objeto = N'gold.mineria_metricas_clustering'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_metricas_clustering;
        IF OBJECT_ID('tempdb..#s5') IS NOT NULL DROP TABLE #s5;
        CREATE TABLE #s5 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s5 FROM ' + QUOTENAME(@ruta + N'metricas_clustering.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s5 SET c4 = REPLACE(c4, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s5;
        INSERT INTO gold.mineria_metricas_clustering (k, silueta, ari_minimo, pacientes)
        SELECT TRY_CONVERT(INT,c1), TRY_CONVERT(DECIMAL(8,4),c2), TRY_CONVERT(DECIMAL(8,4),c3), TRY_CONVERT(INT,c4)
        FROM #s5;
        SELECT @carg = COUNT(*) FROM gold.mineria_metricas_clustering;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_perfil_segmento
        SET @objeto = N'gold.mineria_perfil_segmento'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_perfil_segmento;
        IF OBJECT_ID('tempdb..#s6') IS NOT NULL DROP TABLE #s6;
        CREATE TABLE #s6 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500), c5 NVARCHAR(500), c6 NVARCHAR(500), c7 NVARCHAR(500), c8 NVARCHAR(500), c9 NVARCHAR(500), c10 NVARCHAR(500), c11 NVARCHAR(500), c12 NVARCHAR(500), c13 NVARCHAR(500), c14 NVARCHAR(500), c15 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s6 FROM ' + QUOTENAME(@ruta + N'perfil_segmentos.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s6 SET c15 = REPLACE(c15, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s6;
        INSERT INTO gold.mineria_perfil_segmento (cluster, segmento, accion_sugerida, edad_mediana, encuentros_mediana, costo_mediano, urgencias_mediana, preventivos_mediana, vacunas_mediana, diagnosticos_mediana, dx_activos_mediana, categorias_mediana, pacientes, pct_mujeres, pct_fallecidos)
        SELECT TRY_CONVERT(TINYINT,c1), c2, c3, TRY_CONVERT(DECIMAL(8,1),c4), TRY_CONVERT(DECIMAL(10,1),c5), TRY_CONVERT(DECIMAL(18,2),c6), TRY_CONVERT(DECIMAL(10,1),c7), TRY_CONVERT(DECIMAL(10,1),c8), TRY_CONVERT(DECIMAL(10,1),c9), TRY_CONVERT(DECIMAL(10,1),c10), TRY_CONVERT(DECIMAL(10,1),c11), TRY_CONVERT(DECIMAL(10,1),c12), TRY_CONVERT(INT,c13), TRY_CONVERT(DECIMAL(6,1),c14), TRY_CONVERT(DECIMAL(6,1),c15)
        FROM #s6;
        SELECT @carg = COUNT(*) FROM gold.mineria_perfil_segmento;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_riesgo_paciente
        SET @objeto = N'gold.mineria_riesgo_paciente'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_riesgo_paciente;
        IF OBJECT_ID('tempdb..#s7') IS NOT NULL DROP TABLE #s7;
        CREATE TABLE #s7 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s7 FROM ' + QUOTENAME(@ruta + N'riesgo_paciente.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s7 SET c4 = REPLACE(c4, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s7;
        INSERT INTO gold.mineria_riesgo_paciente (paciente_sk, prob_riesgo, nivel_riesgo, real_2022_2026)
        SELECT d.paciente_sk, TRY_CONVERT(DECIMAL(6,4),c2), c3, CASE WHEN TRY_CONVERT(DECIMAL(3,1),c4) = 1 THEN 1 ELSE 0 END
        FROM #s7 JOIN gold.dim_paciente d ON d.paciente_id = c1;
        SELECT @carg = COUNT(*) FROM gold.mineria_riesgo_paciente;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';
        ------ mineria_segmento_paciente
        SET @objeto = N'gold.mineria_segmento_paciente'; SET @t = SYSDATETIME();
        DELETE FROM gold.mineria_segmento_paciente;
        IF OBJECT_ID('tempdb..#s8') IS NOT NULL DROP TABLE #s8;
        CREATE TABLE #s8 (c1 NVARCHAR(500), c2 NVARCHAR(500), c3 NVARCHAR(500), c4 NVARCHAR(500));
        SET @sql = N'BULK INSERT #s8 FROM ' + QUOTENAME(@ruta + N'segmento_paciente.csv', '''') +
                   N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2, FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0a'', CODEPAGE = ''65001'', TABLOCK);';
        EXEC sp_executesql @sql;
        UPDATE #s8 SET c4 = REPLACE(c4, CHAR(13), '');
        SELECT @leidas = COUNT(*) FROM #s8;
        INSERT INTO gold.mineria_segmento_paciente (paciente_sk, cluster, segmento, accion_sugerida)
        SELECT d.paciente_sk, TRY_CONVERT(TINYINT,c2), c3, c4
        FROM #s8 JOIN gold.dim_paciente d ON d.paciente_id = c1;
        SELECT @carg = COUNT(*) FROM gold.mineria_segmento_paciente;
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @t, @leidas, 0, @carg;
        PRINT '   >> ' + @objeto + ': ' + CAST(@carg AS NVARCHAR(20)) + ' filas';

        IF EXISTS (SELECT 1 FROM ctl.etl_log WHERE lote_id = @lote_id AND objeto LIKE 'gold.mineria%' AND filas_leidas <> filas_cargadas)
            THROW 50003, 'Control de cifras: algún resultado de minería no cargó completo (paciente inexistente en Oro o archivo mal formado).', 1;

        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'OK';
        PRINT 'Resultados de minería cargados en ' + CAST(DATEDIFF(SECOND, @inicio_total, SYSDATETIME()) AS NVARCHAR(10)) + ' segundos';
    END TRY
    BEGIN CATCH
        SET @msg = LEFT(ERROR_MESSAGE(), 400);
        EXEC ctl.sp_log @lote_id, 'gold', @objeto, @inicio_total, @estado = 'ERROR', @mensaje = @msg;
        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'ERROR';
        PRINT 'ERROR al cargar resultados de minería: ' + @msg;
        THROW;
    END CATCH;
END;
GO
