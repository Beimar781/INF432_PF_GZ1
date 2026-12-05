"""
INF432 Proyecto Final - Grupo Z1
Preparación de las fuentes ANTES de cargarlas al data warehouse.

Qué hace
--------
1. Lee los CSV originales generados con Synthea (ver data/raw/README.md).
2. Elimina datos personales identificables (nombres, SSN, pasaporte, licencia,
   direcciones, teléfonos, coordenadas y códigos postales), como exige el
   enunciado (sección 4.1, "Ética"). Los identificadores (UUID) se conservan
   porque son claves, no datos personales.
3. Separa las tres fuentes del proyecto:
     - Fuente 1, sistema clínico (CSV):        pacientes, encuentros,
                                               condiciones, vacunas
     - Fuente 2, sistema administrativo (CSV): centros, profesionales,
                                               aseguradoras
     - Fuente 3, catálogo de referencia (XLSX): clasificación de condiciones y
                                               vacunas por tipo de campaña
4. Escribe todo en data/processed/.

No se filtran filas: la ventana de estudio (2017-01 a 2026-11) se aplica en la
capa Plata, para que los rechazos queden registrados.

Uso
---
    python data/00_preparar_datos.py <carpeta_con_csv_de_synthea>
Ejemplo:
    python data/00_preparar_datos.py ./synthea/output/csv
"""
import re
import sys
from pathlib import Path

import pandas as pd

ORIGEN = Path(sys.argv[1]) if len(sys.argv) > 1 else Path("synthea/output/csv")
DESTINO = Path(__file__).resolve().parent / "processed"
DESTINO.mkdir(parents=True, exist_ok=True)

# Columnas que se conservan (todo lo demás, incluidos los datos personales,
# se descarta).
COLUMNAS = {
    # --- Fuente 1: sistema clínico -------------------------------------------
    "patients": ["Id", "BIRTHDATE", "DEATHDATE", "MARITAL", "RACE", "ETHNICITY",
                 "GENDER", "CITY", "STATE", "COUNTY",
                 "HEALTHCARE_EXPENSES", "HEALTHCARE_COVERAGE"],
    "encounters": ["Id", "START", "STOP", "PATIENT", "ORGANIZATION", "PROVIDER",
                   "PAYER", "ENCOUNTERCLASS", "CODE", "DESCRIPTION",
                   "BASE_ENCOUNTER_COST", "TOTAL_CLAIM_COST", "PAYER_COVERAGE",
                   "REASONCODE", "REASONDESCRIPTION"],
    "conditions": ["START", "STOP", "PATIENT", "ENCOUNTER", "CODE", "DESCRIPTION"],
    "immunizations": ["DATE", "PATIENT", "ENCOUNTER", "CODE", "DESCRIPTION",
                      "BASE_COST"],
    # --- Fuente 2: sistema administrativo ------------------------------------
    # (se quitan ADDRESS, ZIP, PHONE, LAT, LON y NAME de profesionales)
    "organizations": ["Id", "NAME", "CITY", "STATE", "REVENUE", "UTILIZATION"],
    "providers": ["Id", "ORGANIZATION", "GENDER", "SPECIALITY", "CITY", "STATE",
                  "ENCOUNTERS", "PROCEDURES"],
    "payers": ["Id", "NAME", "OWNERSHIP", "AMOUNT_COVERED", "AMOUNT_UNCOVERED",
               "REVENUE", "COVERED_ENCOUNTERS", "UNCOVERED_ENCOUNTERS",
               "UNIQUE_CUSTOMERS", "MEMBER_MONTHS"],
}

# Tablas grandes: se dividen en partes (cada parte repite el encabezado) para
# que cada archivo pese menos de 20 MB y se pueda subir a GitHub sin problemas.
FILAS_POR_PARTE = {"encounters": 45_000, "conditions": 90_000}
FUENTE = {"patients": "clinico", "encounters": "clinico", "conditions": "clinico",
          "immunizations": "clinico", "organizations": "administrativo",
          "providers": "administrativo", "payers": "administrativo"}
ARCHIVOS = []  # (fuente, archivo, tabla_bronce, orden)


def escribir_csv(df, nombre):
    # CRLF y UTF-8 sin BOM: formato que lee BULK INSERT (FORMAT = 'CSV')
    df.to_csv(DESTINO / nombre, index=False, encoding="utf-8", lineterminator="\r\n")


# Se borran los CSV anteriores para no dejar partes huérfanas
for viejo in DESTINO.glob("*.csv"):
    viejo.unlink()

for tabla, cols in COLUMNAS.items():
    df = pd.read_csv(ORIGEN / f"{tabla}.csv", usecols=cols, dtype=str)[cols]
    prefijo = "cli" if FUENTE[tabla] == "clinico" else "adm"
    destino = f"bronze.{prefijo}_{tabla}"
    n = FILAS_POR_PARTE.get(tabla)
    if n and len(df) > n:
        partes = [df.iloc[i:i + n] for i in range(0, len(df), n)]
        for k, parte in enumerate(partes, start=1):
            nombre = f"{tabla}_p{k:02d}.csv"
            escribir_csv(parte, nombre)
            ARCHIVOS.append((FUENTE[tabla], nombre, destino, k))
    else:
        escribir_csv(df, f"{tabla}.csv")
        ARCHIVOS.append((FUENTE[tabla], f"{tabla}.csv", destino, 1))
    print(f"{tabla:15s} {len(df):>9,d} filas  {len(cols)} columnas")

# ---------------------------------------------------------------------------
# Fuente 3: catálogo de referencia (Excel), elaborado por el grupo.
# Clasifica cada condición y cada vacuna que aparece en los datos según el
# tipo de campaña de salud que podría atenderla. La clasificación es criterio
# del grupo (no es un estándar oficial); los nombres de las condiciones siguen
# la terminología SNOMED CT que usa Synthea.
# ---------------------------------------------------------------------------
REGLAS_CONDICION = [  # (patrón, categoría, campaña sugerida); el orden importa
    (r"gingiv|dental|tooth|teeth|molar|alveol|caries|periodont|torus|tongue tie",
     "Salud bucal", "Higiene y control odontológico escolar y adulto"),
    (r"coronavirus|covid|sars", "COVID-19", "Vacunación y refuerzos COVID-19"),
    (r"miscarriage|pregnan|prenatal|preeclam|eclampsia|ectopic|fetal|fetus|ovum|"
     r"uterine|infertil|neonat|childbirth|abortion|postpartum",
     "Salud materno-infantil", "Control prenatal y salud materno-infantil"),
    (r"congenital|chromosom|palsy|hydrocephalus|meningomyelocele|chiari|"
     r"intellectual|attention deficit|cystic fibrosis",
     "Neurodesarrollo y congénitas", "Detección temprana y atención de condiciones congénitas"),
    (r"diabet|glyc|hyperlipid|triglycerid|cholesterol|metabolic|hypertens|"
     r"ischemi|heart|myocard|coronary|angina|kidney|renal|albuminuria|proteinuria|"
     r"obes|stroke|cardiac|valve|atrial|embol|thromb|cerebrovascular|infarction|"
     r"thyroid|urine",
     "Cardiometabólica y renal", "Detección temprana de hipertensión, diabetes y riesgo cardiovascular"),
    (r"sinusit|pharyng|bronch|asthma|pneumon|sore throat|respirat|influenza|"
     r"rhinit|cough|tonsill|laryng|chronic obstructive|emphysema|apnea|otitis|hypoxemia",
     "Respiratoria y ORL", "Vacunación antigripal y prevención de infecciones respiratorias"),
    (r"overdose|drug|abuse|alcohol|opioid|depress|anxiety|bipolar|schizo|suicid|"
     r"sleep|insomnia|stress|dependence|addict",
     "Salud mental y adicciones", "Prevención de adicciones y salud mental"),
    (r"cancer|carcinoma|neoplasm|tumor|polyp|malignan|leukemia|lymphoma|melanoma|myeloma",
     "Oncológica y cribado", "Cribado de cáncer (colon, mama, cuello uterino, próstata)"),
    (r"laceration|fracture|sprain|concussion|injur|whiplash|burn|dislocat|"
     r"wound|contusion|trauma|strain|meniscus",
     "Traumatismos", "Prevención de accidentes y traumatismos"),
    (r"osteo|arthrit|back pain|scolio|rheumat|bursitis|tendon|fibromyalg",
     "Musculoesquelética", "Prevención y rehabilitación musculoesquelética"),
    (r"migraine|seizure|epilep|alzheimer|dementia|parkinson|neuropath|headache|"
     r"dystonia|paralysis",
     "Neurológica", "Detección y seguimiento de enfermedades neurológicas"),
    (r"cystitis|urinary tract|sepsis|septic|shock|infect|streptococ|hepatit|hiv|"
     r"immune deficiency|tubercul|appendic|appendix|cellulitis|abscess|nephritis",
     "Infecciosa", "Control de infecciones y vacunación"),
    (r"anemia|coagulation|neutropenia|thrombocyt|hemophil",
     "Hematológica", "Detección y tratamiento de anemia y trastornos de la sangre"),
    (r"dermatitis|eczema|psoria|allerg|rash",
     "Dermatológica y alérgica", "Prevención y atención de alergias y enfermedades de la piel"),
    (r"gastro|reflux|gallbladder|bowel|colitis|anus|salivation|ulcer|hernia",
     "Digestiva", "Educación alimentaria y detección de enfermedades digestivas"),
]
REGLAS_VACUNA = [  # (patrón, enfermedad objetivo, grupo objetivo)
    (r"influenza", "Influenza", "Toda la población, en especial niños y adultos mayores"),
    (r"covid", "COVID-19", "Población adulta y de riesgo"),
    (r"pneumococcal|pcv", "Neumococo", "Niños pequeños y adultos mayores"),
    (r"meningococcal|mcv4", "Enfermedad meningocócica", "Adolescentes"),
    (r"dtap|tdap|\btd\b|tetanus|diphtheria", "Difteria, tétanos y tos ferina", "Niños y refuerzo en adultos"),
    (r"ipv|polio", "Poliomielitis", "Niños"),
    (r"hpv", "Virus del papiloma humano", "Adolescentes"),
    (r"hib", "Haemophilus influenzae tipo b", "Niños pequeños"),
    (r"hep b", "Hepatitis B", "Recién nacidos, niños y adultos de riesgo"),
    (r"hep a", "Hepatitis A", "Niños y adultos de riesgo"),
    (r"zoster", "Herpes zóster", "Adultos mayores"),
    (r"mmr", "Sarampión, rubéola y paperas", "Niños"),
    (r"varicella", "Varicela", "Niños"),
    (r"rotavirus", "Rotavirus", "Lactantes"),
]


def tipo_semantico(texto: str) -> str:
    m = re.search(r"\(([^()]+)\)\s*$", texto)
    return m.group(1) if m else "sin_tipo"


def clasificar_condicion(texto: str):
    if tipo_semantico(texto) != "disorder":
        return "No es enfermedad (hallazgo o situación)", "No aplica"
    t = texto.lower()
    for patron, cat, camp in REGLAS_CONDICION:
        if re.search(patron, t):
            return cat, camp
    return "Otras enfermedades", "Atención general"


def clasificar_vacuna(texto: str):
    t = texto.lower()
    for patron, enf, grupo in REGLAS_VACUNA:
        if re.search(patron, t):
            return enf, grupo
    return "Otra", "Sin clasificar"


cond = pd.concat([pd.read_csv(f, usecols=["DESCRIPTION"], dtype=str) for f in sorted(DESTINO.glob("conditions*.csv"))])
conds = sorted(cond["DESCRIPTION"].dropna().unique())
hoja_cond = pd.DataFrame({"descripcion_snomed": conds})
hoja_cond["tipo_semantico"] = hoja_cond["descripcion_snomed"].map(tipo_semantico)
hoja_cond[["categoria", "campana_sugerida"]] = hoja_cond["descripcion_snomed"].apply(
    lambda x: pd.Series(clasificar_condicion(x)))

vac = pd.read_csv(DESTINO / "immunizations.csv", usecols=["DESCRIPTION"], dtype=str)
vacs = sorted(vac["DESCRIPTION"].dropna().unique())
hoja_vac = pd.DataFrame({"descripcion_vacuna": vacs})
hoja_vac[["enfermedad_objetivo", "grupo_objetivo"]] = hoja_vac["descripcion_vacuna"].apply(
    lambda x: pd.Series(clasificar_vacuna(x)))

notas = pd.DataFrame({"nota": [
    "Catálogo elaborado por el Grupo Z1 (INF432, UAGRM) para el proyecto final.",
    "Clasifica las condiciones y vacunas de los datos de Synthea según el tipo de campaña de salud.",
    "La clasificación es criterio del grupo; no es un estándar oficial.",
    "Los nombres de las condiciones siguen la terminología SNOMED CT usada por Synthea.",
    "Datos clínicos: Synthea (MITRE), datos sintéticos de dominio público. Ver README.",
]})
with pd.ExcelWriter(DESTINO / "catalogo_clasificacion.xlsx", engine="openpyxl") as xw:
    hoja_cond.to_excel(xw, sheet_name="condiciones", index=False)
    hoja_vac.to_excel(xw, sheet_name="vacunas", index=False)
    notas.to_excel(xw, sheet_name="notas", index=False)

print(f"catalogo_clasificacion.xlsx: {len(hoja_cond)} condiciones, {len(hoja_vac)} vacunas")
print(hoja_cond["categoria"].value_counts().to_string())


# El Excel es la fuente 3. Como BULK INSERT no lee .xlsx, cada hoja se exporta
# tal cual a CSV y esa copia es la que carga Bronce.
escribir_csv(hoja_cond, "catalogo_condiciones.csv")
escribir_csv(hoja_vac, "catalogo_vacunas.csv")
ARCHIVOS.append(("referencia", "catalogo_condiciones.csv", "bronze.ref_cat_condiciones", 1))
ARCHIVOS.append(("referencia", "catalogo_vacunas.csv", "bronze.ref_cat_vacunas", 1))

# Lista de archivos que usa el procedimiento de carga de Bronce (tabla ctl.fuentes)
sql = Path(__file__).resolve().parent.parent / "sql" / "00_base_y_esquemas" / "03_ctl_fuentes.sql"
filas = ",\n".join(f"    ('{f}', '{a}', '{t}', {o})" for f, a, t, o in ARCHIVOS)
sql.write_text(
    "/*\n===============================================================================\n"
    "Lista de archivos de las fuentes (generada por data/00_preparar_datos.py)\n"
    "NO editar a mano: se regenera al ejecutar el script de preparación.\n"
    "===============================================================================\n*/\n\n"
    "USE DW_Salud;\nGO\n\nTRUNCATE TABLE ctl.fuentes;\nGO\n\n"
    "INSERT INTO ctl.fuentes (fuente, archivo, tabla_destino, orden) VALUES\n" + filas + ";\nGO\n",
    encoding="utf-8")
print(f"{len(ARCHIVOS)} archivos listos; lista en {sql.name}")
