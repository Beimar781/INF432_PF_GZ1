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
| Luis Fernando Buceta Pesoa | 217060021 | Capa Plata (Bronce → Plata) |
| Miguel Angel Quisbert Aruquipa | 217040871 | Capa oro (Bronce → Plata →oro) |
| _(completar)_ | _(completar)_ | _(completar)_ |

## Rubro y organización

**Salud.** Red hospitalaria (escenario construido sobre datos públicos sintéticos de
Synthea, ambientado en Massachusetts). Se analizan atenciones, enfermedades y
vacunación por edad, sexo y zona para decidir campañas de salud y mejorar el servicio.

## Decisiones que apoya el sistema

| N.º | Decisión | Decisor | Frecuencia | Técnica |
|---|---|---|---|---|
| D1 | Cuántas dosis y personal destinar a campañas de vacunación cada mes | Jefe de inmunizaciones | Mensual | Prophet y ARIMA |
| D2 | A qué pacientes priorizar para seguimiento de enfermedades crónicas | Director médico | Trimestral | Clasificación |
| D3 | Dónde y para qué edad y sexo reforzar el servicio | Gerente de servicios | Trimestral | Agrupamiento |

_(La matriz completa, con KPI y fórmulas, está en el informe: `docs/`.)_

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
sql/         00_base_y_esquemas · 01_bronze · 02_silver · 03_gold · 04_consultas · ejecutar_todo.sql
mineria/     notebooks de Prophet, ARIMA y los dos algoritmos adicionales
powerbi/     informes (.pbix y .pdf)
docs/        informe técnico, bitácora ETL y diapositivas
```

## Cómo reconstruir todo

**Requisitos:** SQL Server con SSMS (o VS Code con la extensión *SQL Server (mssql)*),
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

_(Plata, Oro, minería y Power BI se documentan aquí al terminar cada parte.)_

## Estado del proyecto

- [x] Estructura, datos anonimizados y base con esquemas y control
- [x] Capa Bronce
- [x] Capa Plata
- [ ] Capa Oro
- [ ] Consultas analíticas
- [ ] Minería de datos (Prophet, ARIMA y dos algoritmos)
- [ ] Informes en Power BI
- [ ] Informe técnico, bitácora ETL y diapositivas

## Declaración de uso de inteligencia artificial

Se usó Claude (Anthropic) como asistente para generar el código base de los scripts, los
notebooks y los borradores de documentos. Cada integrante revisa, ejecuta y debe poder
explicar su parte. El detalle va en el anexo B del informe.
