# INF432 · Proyecto Final · Grupo Z1

**Sistema de soporte a la decisión para una red hospitalaria**
Data warehouse en SQL Server con capas Bronce, Plata y Oro · Prophet y ARIMA ·
dos algoritmos de minería · informes en Power BI.

Universidad Autónoma «Gabriel René Moreno» · Facultad de Ingeniería en Ciencias de la
Computación y Telecomunicaciones · INF432 Sistemas para el Soporte a la Toma de Decisiones ·
Gestión II/2026

## Integrantes

| Integrante | Registro | Rol |
|---|---|---|
| Beimar Rios Benavides | 217042414 | Estructura, datos anonimizados, base y control, capa Bronce, minería de datos |
| Luis Fernando Buceta Pesoa | 217060021 | Capa Plata (Bronce → Plata) |
| Miguel Angel Quisbert Aruquipa | 217040871 | Capa Oro (Plata → Oro, modelo en estrella) |

## Rubro y organización

**Salud.** Red hospitalaria (escenario construido sobre datos públicos sintéticos de
Synthea, ambientado en Massachusetts). Se analizan atenciones, enfermedades y
vacunación por edad, sexo y zona para decidir campañas de salud y mejorar el servicio.

## Decisiones que apoya el sistema

| N.º | Decisión | Decisor | Frecuencia | Técnica |
|---|---|---|---|---|
| D1 | Cuánto personal, camas y presupuesto asignar cada mes del próximo año | Gerente de operaciones clínicas | Anual, con revisión mensual | Prophet y ARIMA (comparados con una referencia estacional) |
| D2 | A qué pacientes convocar al tamizaje cardiometabólico | Director médico | Trimestral | Árbol de decisión |
| D3 | Qué campaña y servicio reforzar para cada tipo de paciente | Gerente de servicios | Semestral | k-means (4 segmentos) |

_(La matriz completa, con KPI y fórmulas, está en el informe técnico: `docs/INF432_PF_GZ1_Informe.pdf`, sección 2.1. El plan de puesta en marcha, el reentrenamiento y los umbrales de monitoreo están en la sección 9, Tablas 16 y 17.)_

## Fuentes de datos

| Fuente | Tipo | Contenido |
|---|---|---|
| 1. Sistema clínico | CSV | Pacientes, encuentros, condiciones y vacunas |
| 2. Sistema administrativo | CSV | Centros de salud, profesionales y aseguradoras |
| 3. Catálogo de referencia | Excel | Clasificación de condiciones y vacunas por tipo de campaña (elaborado por el grupo) |

Origen, licencia y parámetros de generación: [`data/raw/README.md`](data/raw/README.md).
No hay datos personales: se eliminaron nombres, SSN, pasaporte, direcciones y teléfonos
antes de cargar al DW (`data/00_preparar_datos.py`).

## Estructura del repositorio

```
data/        raw (origen), processed (fuentes anonimizadas listas para cargar)
sql/         00_base_y_esquemas · 01_bronze · 02_silver · 03_gold · 04_consultas · mineria · ejecutar_todo.sql
mineria/     notebooks de Prophet, ARIMA y los dos algoritmos adicionales
powerbi/     informe de Power BI (.pbix y .pdf)
docs/        informe técnico, bitácora ETL, diapositivas y diccionario de datos
```

## Cómo reconstruir todo

**Requisitos:** **SQL Server 2022 o superior** (la dimensión de fechas usa `GENERATE_SERIES`, que no existe en versiones anteriores), con SSMS (o VS Code con la extensión *SQL Server (mssql)*),
Python 3.10+ y Power BI Desktop.

### Paso 1. Copiar los archivos de datos

SQL Server lee los archivos con la cuenta de su servicio, que normalmente no tiene acceso
al Escritorio ni a Documentos. En PowerShell, desde la carpeta del repositorio:

```powershell
New-Item -ItemType Directory -Force -Path "C:\sql\dwh_salud\data"
Copy-Item "data\processed\*.csv" "C:\sql\dwh_salud\data" -Force
```

Si se usa otra carpeta, cambiar el valor `ruta_datos` en `sql/00_base_y_esquemas/02_control.sql`
(termina con `\`).

### Paso 2. Capas del data warehouse

Ejecutar en SSMS, en orden:

1. `sql/00_base_y_esquemas/01_crear_base.sql` — **elimina y recrea la base `DW_Salud`**
2. `sql/00_base_y_esquemas/02_control.sql`
3. `sql/00_base_y_esquemas/03_ctl_fuentes.sql`
4. `sql/01_bronze/01_ddl_bronze.sql`
5. `sql/01_bronze/02_proc_load_bronze.sql`
6. `EXEC bronze.load_bronze;`
7. `sql/01_bronze/03_validar_bronze.sql`

O todo junto: abrir `sql/ejecutar_todo.sql` con el **modo SQLCMD** activado.

### Paso 3. Plata y Oro

Con la base ya creada, ejecutar en este orden (o `sql/ejecutar_todo.sql` en modo SQLCMD, que hace todo desde el paso 2):

1. `sql/02_silver/01_ddl_silver.sql`, `02_proc_load_silver.sql`, luego `EXEC silver.load_silver;` y `03_validar_silver.sql`
2. `sql/03_gold/01_ddl_gold.sql`, `02_proc_load_gold.sql`, luego `EXEC gold.load_gold;` y `03_validar_gold.sql`
3. `sql/04_consultas/01_consultas_analiticas.sql` (siete consultas, C1 a C7)

Cada carga escribe sus cifras en `ctl.etl_log` y las filas rechazadas en `ctl.rechazos`. La carga completa se puede repetir sin duplicar datos.

### Paso 4. Minería de datos

La minería **lee la capa Oro**, por lo que debe estar cargada antes (paso 3).

1. En SSMS, ejecutar `sql/mineria/01_vistas_mineria.sql` y `sql/mineria/02_tablas_resultados.sql`.
2. Ejecutar los tres notebooks de `mineria/` (semilla 42; instalación con `pip install -r mineria/requirements.txt`). Dejan sus resultados en `mineria/resultados/`. Detalle en `mineria/README.md`.
3. Copiar los CSV de resultados a la ruta que lee SQL Server (`ruta_resultados` de `ctl.config`, por defecto `C:\sql\dwh_salud\resultados\`):

```powershell
New-Item -ItemType Directory -Force -Path "C:\sql\dwh_salud\resultados"
Copy-Item "mineria\resultados\*.csv" "C:\sql\dwh_salud\resultados" -Force
```

4. En SSMS, ejecutar `sql/mineria/03_proc_load_mineria.sql` (crea el procedimiento) y luego:

```sql
EXEC gold.load_mineria;
```

5. Ejecutar `sql/mineria/04_validar_mineria.sql` para comprobar que los extractos coinciden con las vistas de Oro y que los resultados cargados cuadran.

### Paso 5. Power BI

Abrir `powerbi/INF432_PF_GZ1_Informes.pbix`, ajustar el servidor en *Transformar datos → Configuración de origen de datos* y actualizar. Se conecta solo a la capa Oro (siete páginas).

## Estado del proyecto

- [x] Estructura, datos anonimizados y base con esquemas y control
- [x] Capa Bronce
- [x] Capa Plata (Fernando)
- [x] Capa Oro (Miguel)
- [x] Consultas analíticas (trabajo conjunto)
- [x] Minería de datos (Prophet, ARIMA, árbol de decisión y k-means)
- [x] Informe de Power BI (trabajo conjunto)
- [x] Informe técnico, bitácora ETL y diapositivas (trabajo conjunto)

## Declaración de uso de inteligencia artificial

Se usó Claude (Anthropic) como asistente para generar el código base de los scripts, los
notebooks y los borradores de documentos. Cada integrante revisa, ejecuta y debe poder
explicar su parte. El detalle va en el anexo B del informe.

## Limitaciones

Datos sintéticos; el modelo tiene 3 hechos y 9 dimensiones; en la validación cruzada la referencia estacional supera a Prophet y a ARIMA (se reporta tal cual).
