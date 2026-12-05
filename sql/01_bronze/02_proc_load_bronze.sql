/*
===============================================================================
Procedimiento almacenado: bronze.load_bronze  (fuentes -> Bronce)
===============================================================================
Propósito:
    Carga cada archivo listado en ctl.fuentes en su tabla de Bronce, SIN
    transformar nada. Es re-ejecutable: antes de cargar vacía cada tabla
    (TRUNCATE), por lo que ejecutarlo dos veces seguidas no duplica datos.

    - La carpeta de los archivos sale de ctl.config (clave 'ruta_datos').
    - Escribe en la bitácora (ctl.etl_log) una fila por tabla con sus filas.
    - Parámetro @lote_id: si se ejecuta dentro de la carga completa, recibe el
      lote; si se ejecuta solo, abre uno propio.

Uso:
    EXEC bronze.load_bronze;
===============================================================================
*/

USE DW_Salud;
GO

CREATE OR ALTER PROCEDURE bronze.load_bronze
    @lote_id INT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @propio BIT = 0,
            @ruta   NVARCHAR(400) = (SELECT valor FROM ctl.config WHERE clave = 'ruta_datos'),
            @tabla  NVARCHAR(100), @archivo NVARCHAR(100), @vista NVARCHAR(130),
            @sql    NVARCHAR(MAX), @antes BIGINT, @despues BIGINT,
            @inicio_tabla DATETIME2, @filas_tabla BIGINT, @tabla_actual NVARCHAR(100) = N'',
            @inicio_total DATETIME2 = SYSDATETIME();

    IF @lote_id IS NULL
    BEGIN
        EXEC ctl.sp_iniciar_lote @tipo = 'bronze', @lote_id = @lote_id OUTPUT;
        SET @propio = 1;
    END;

    -- Lista de archivos en orden de carga
    SELECT ROW_NUMBER() OVER (ORDER BY tabla_destino, orden) AS n, tabla_destino, archivo
    INTO #cola
    FROM ctl.fuentes;

    DECLARE @i INT = 1, @total INT = (SELECT COUNT(*) FROM #cola);

    BEGIN TRY
        PRINT '================================================';
        PRINT 'Cargando la capa Bronce';
        PRINT '================================================';

        WHILE @i <= @total
        BEGIN
            SELECT @tabla = tabla_destino, @archivo = archivo FROM #cola WHERE n = @i;
            SET @vista = REPLACE(@tabla, N'bronze.', N'bronze.vw_');

            -- Al empezar una tabla nueva: cerrar la anterior en la bitácora y vaciar la nueva
            IF @tabla <> @tabla_actual
            BEGIN
                IF @tabla_actual <> N''
                BEGIN
                    SET @sql = N'SELECT @n = COUNT(*) FROM ' + @tabla_actual;
                    EXEC sp_executesql @sql, N'@n BIGINT OUTPUT', @n = @filas_tabla OUTPUT;
                    EXEC ctl.sp_log @lote_id, 'bronze', @tabla_actual, @inicio_tabla,
                         @filas_leidas = @filas_tabla, @filas_rechazadas = 0, @filas_cargadas = @filas_tabla;
                    PRINT '   >> ' + @tabla_actual + ': ' + CAST(@filas_tabla AS NVARCHAR(20)) + ' filas';
                END;
                SET @tabla_actual = @tabla;
                SET @inicio_tabla = SYSDATETIME();
                PRINT '>> Tabla: ' + @tabla;
                SET @sql = N'TRUNCATE TABLE ' + @tabla;
                EXEC sp_executesql @sql;
            END;

            -- Cantidad de filas antes de cargar este archivo
            SET @sql = N'SELECT @n = COUNT(*) FROM ' + @tabla;
            EXEC sp_executesql @sql, N'@n BIGINT OUTPUT', @n = @antes OUTPUT;

            SET @sql = N'BULK INSERT ' + @vista + N' FROM ' + QUOTENAME(@ruta + @archivo, '''')
                     + N' WITH (FORMAT = ''CSV'', FIELDQUOTE = ''"'', FIRSTROW = 2,'
                     + N' FIELDTERMINATOR = '','', ROWTERMINATOR = ''0x0d0a'','
                     + N' CODEPAGE = ''65001'', TABLOCK);';
            EXEC sp_executesql @sql;

            -- Auditoría: qué archivo y qué lote cargaron las filas nuevas
            SET @sql = N'UPDATE ' + @tabla + N' SET dwh_lote_id = @l, dwh_archivo = @a WHERE dwh_archivo IS NULL';
            EXEC sp_executesql @sql, N'@l INT, @a NVARCHAR(100)', @l = @lote_id, @a = @archivo;

            SET @sql = N'SELECT @n = COUNT(*) FROM ' + @tabla;
            EXEC sp_executesql @sql, N'@n BIGINT OUTPUT', @n = @despues OUTPUT;
            PRINT '      ' + @archivo + ': ' + CAST(@despues - @antes AS NVARCHAR(20)) + ' filas';

            SET @i += 1;
        END;

        -- Cerrar la última tabla
        SET @sql = N'SELECT @n = COUNT(*) FROM ' + @tabla_actual;
        EXEC sp_executesql @sql, N'@n BIGINT OUTPUT', @n = @filas_tabla OUTPUT;
        EXEC ctl.sp_log @lote_id, 'bronze', @tabla_actual, @inicio_tabla,
             @filas_leidas = @filas_tabla, @filas_rechazadas = 0, @filas_cargadas = @filas_tabla;
        PRINT '   >> ' + @tabla_actual + ': ' + CAST(@filas_tabla AS NVARCHAR(20)) + ' filas';

        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'OK';

        PRINT '================================================';
        PRINT 'Bronce cargada en ' + CAST(DATEDIFF(SECOND, @inicio_total, SYSDATETIME()) AS NVARCHAR(10)) + ' segundos';
        PRINT '================================================';
    END TRY
    BEGIN CATCH
        DECLARE @msg NVARCHAR(400) = LEFT(ERROR_MESSAGE(), 400);
        EXEC ctl.sp_log @lote_id, 'bronze', @tabla_actual, @inicio_total,
             @estado = 'ERROR', @mensaje = @msg;
        IF @propio = 1 EXEC ctl.sp_cerrar_lote @lote_id, 'ERROR';
        PRINT 'ERROR al cargar Bronce: ' + @msg;
        THROW;
    END CATCH;
END;
GO
