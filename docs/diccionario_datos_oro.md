# Diccionario de datos: capa Oro (esquema `gold`)

Modelo estrella con **3 tablas de hechos** y **9 dimensiones**. En cada dimensión la fila `-1` es el miembro "Sin dato". Los nombres de columnas están en español para el tablero de Power BI. Las dimensiones se cargan con SCD tipo 1 (se sobrescribe el valor que cambia). Los montos están en USD (datos sintéticos de Synthea).

## Hechos

### gold.fact_encuentros
Grano: **un encuentro clínico** (consulta, urgencia, internación, control...). Fuente: `silver.encounters`.
| Columna | Tipo | Descripción |
|---|---|---|
| encuentro_sk | BIGINT (PK) | Llave sustituta del hecho |
| fecha_key | INT (FK dim_fecha) | Fecha de inicio del encuentro (yyyymmdd) |
| paciente_sk | INT (FK dim_paciente) | Paciente atendido |
| grupo_etario_sk | INT (FK dim_grupo_etario) | Grupo de edad del paciente el día del encuentro |
| centro_sk | INT (FK dim_centro) | Centro de salud |
| profesional_sk | INT (FK dim_profesional) | Profesional que atendió |
| aseguradora_sk | INT (FK dim_aseguradora) | Aseguradora que paga |
| tipo_encuentro_sk | INT (FK dim_tipo_encuentro) | Clase de encuentro |
| encuentro_id | NVARCHAR(50) | Identificador original (dimensión degenerada) |
| edad_anios | SMALLINT | Edad del paciente en la fecha del encuentro |
| duracion_min | INT | Duración en minutos |
| costo_base | DECIMAL(18,2) | Costo base del encuentro |
| costo_total | DECIMAL(18,2) | Costo total facturado (claim) |
| cobertura_aseguradora | DECIMAL(18,2) | Monto que cubre la aseguradora |
| pago_paciente | DECIMAL(18,2) | `costo_total - cobertura_aseguradora` |
| cantidad | TINYINT | Siempre 1 (para contar encuentros con SUM) |
| dwh_fecha_carga | DATETIME2 | Auditoría: cuándo se cargó |

### gold.fact_diagnosticos
Grano: **un diagnóstico de enfermedad de un paciente** (solo tipo semántico `disorder`; hallazgos y situaciones no se cargan). Fuente: `silver.conditions`.
| Columna | Tipo | Descripción |
|---|---|---|
| diagnostico_sk | BIGINT (PK) | Llave sustituta |
| fecha_key | INT (FK dim_fecha) | Fecha de inicio del diagnóstico |
| paciente_sk, grupo_etario_sk, centro_sk, condicion_sk | INT (FK) | Paciente, grupo de edad al diagnóstico, centro del encuentro asociado, enfermedad |
| encuentro_id | NVARCHAR(50) | Encuentro donde se registró |
| edad_anios | SMALLINT | Edad al momento del diagnóstico |
| duracion_dias | INT | Días hasta la fecha de fin; NULL si sigue activa |
| esta_activa | BIT | 1 si no tiene fecha de fin (condición crónica o vigente) |
| cantidad | TINYINT | Siempre 1 |
| dwh_fecha_carga | DATETIME2 | Auditoría |

### gold.fact_vacunas
Grano: **una dosis aplicada**. Fuente: `silver.immunizations`.
| Columna | Tipo | Descripción |
|---|---|---|
| vacunacion_sk | BIGINT (PK) | Llave sustituta |
| fecha_key, paciente_sk, grupo_etario_sk, centro_sk, vacuna_sk | INT (FK) | Fecha, paciente, grupo de edad, centro del encuentro, vacuna |
| encuentro_id | NVARCHAR(50) | Encuentro donde se aplicó |
| edad_anios | SMALLINT | Edad al vacunarse |
| costo | DECIMAL(18,2) | Costo base de la dosis |
| cantidad | TINYINT | Siempre 1 |
| dwh_fecha_carga | DATETIME2 | Auditoría |

## Dimensiones
| Tabla | Clave de negocio | Atributos | Fuente |
|---|---|---|---|
| **dim_fecha** | fecha_key (yyyymmdd) | fecha, anio, trimestre, mes, nombre_mes, anio_mes, primer_dia_mes, dia, dia_semana (1=lunes), nombre_dia, es_fin_de_semana. Generada 2017-01-01 a 2026-12-31 | Generada |
| **dim_paciente** | paciente_id | sexo, fecha_nacimiento, anio_nacimiento, raza, etnia, estado_civil, condado, ciudad, estado, esta_fallecido, fecha_defuncion | silver.patients |
| **dim_grupo_etario** | grupo_etario_sk | grupo (0-4, 5-14, 15-24, 25-44, 45-64, 65+), edad_min, edad_max, orden. Fija | Definida en DDL |
| **dim_centro** | centro_id | nombre, ciudad, estado | silver.organizations |
| **dim_profesional** | profesional_id | especialidad, sexo | silver.providers |
| **dim_aseguradora** | aseguradora_id | nombre, tipo (GOVERNMENT, PRIVATE, NO_INSURANCE) | silver.payers |
| **dim_tipo_encuentro** | clase | descripcion (etiqueta en español) | silver.encounters |
| **dim_condicion** | descripcion_snomed | codigo_snomed, enfermedad (sin sufijo), tipo_semantico, categoria, campana_sugerida | silver.cat_condiciones (fuente 3) |
| **dim_vacuna** | descripcion_vacuna | codigo_cvx, enfermedad_objetivo, grupo_objetivo | silver.cat_vacunas (fuente 3) |

Todas las dimensiones con SK identidad (`*_sk`) incluyen `dwh_fecha_carga` y `dwh_fecha_actualiza` (esta última solo se llena cuando SCD1 sobrescribe un cambio).

## Reglas de calidad y control
- Cifras de control por tabla en `ctl.etl_log` (capa `gold`): filas origen = filas cargadas, y suma de `costo_total` / `costo` origen = destino (diferencia 0).
- Un hecho cuyo atributo no existe apunta a `-1`. En la carga actual solo 30 diagnósticos quedan con centro desconocido (su encuentro cae fuera de la ventana de estudio).
- Las FK están activas y verificadas (`is_not_trusted = 0`).
