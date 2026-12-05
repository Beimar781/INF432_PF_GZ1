"""Genera los extractos CSV de mineria/datos/ con la MISMA lógica que las vistas
gold.vw_mineria_* (sql/mineria/01_vistas_mineria.sql) y las reglas de Plata/Oro.

Sirve para ejecutar los notebooks sin conexión a SQL Server. Los totales se
verificaron contra Oro con sql/mineria/02_verificar_extractos.sql.

Uso:  python mineria/00_generar_extractos.py
"""
import glob
from pathlib import Path

import numpy as np
import pandas as pd

RAIZ = Path(__file__).resolve().parents[1]
P = RAIZ / "data" / "processed"
SAL = RAIZ / "mineria" / "datos"
SAL.mkdir(exist_ok=True)
VI, VF = pd.Timestamp("2017-01-01"), pd.Timestamp("2026-11-30")   # ventana de estudio (ctl.config)
CORTE = pd.Timestamp("2021-12-31")                                # corte del modelo D2


def leer(patron):
    return pd.concat([pd.read_csv(f, dtype=str) for f in sorted(glob.glob(str(P / patron)))], ignore_index=True)


def edad(nac, ref):
    """Años cumplidos de `nac` a `ref` (igual que DATEDIFF(YEAR)-ajuste de las vistas)."""
    e = ref.dt.year - nac.dt.year if hasattr(ref, "dt") else ref.year - nac.dt.year
    mmdd_n = nac.dt.month * 100 + nac.dt.day
    mmdd_r = (ref.dt.month * 100 + ref.dt.day) if hasattr(ref, "dt") else (ref.month * 100 + ref.day)
    return e - (mmdd_n > mmdd_r).astype(int)


pac = pd.read_csv(P / "patients.csv", dtype=str)
pac["nac"] = pd.to_datetime(pac.BIRTHDATE)
pac["def"] = pd.to_datetime(pac.DEATHDATE)
pac["sexo"] = pac.GENDER.map({"M": "Masculino", "F": "Femenino"}).fillna("Sin dato")
pac["raza"] = pac.RACE.str.lower().map({"white": "Blanca", "black": "Negra", "asian": "Asiática", "native": "Nativa", "other": "Otra"}).fillna("Sin dato")
pac["etnia"] = pac.ETHNICITY.str.lower().map({"hispanic": "Hispano", "nonhispanic": "No hispano"}).fillna("Sin dato")
pac["estado_civil"] = pac.MARITAL.str.upper().map({"M": "Casado/a", "S": "Soltero/a"}).fillna("Sin dato")
pac = pac.rename(columns={"Id": "pid"})
ids = set(pac.pid)

enc = leer("encounters_p*.csv")
enc["fecha"] = pd.to_datetime(enc.START.str[:10])
enc = enc[(enc.fecha >= VI) & (enc.fecha <= VF) & enc.PATIENT.isin(ids)].copy()
enc["costo"] = enc.TOTAL_CLAIM_COST.astype(float)
enc["clase"] = enc.ENCOUNTERCLASS.str.lower()

imm = leer("immunizations.csv")
imm["fecha"] = pd.to_datetime(imm.DATE.str[:10])
imm = imm[(imm.fecha >= VI) & (imm.fecha <= VF) & imm.PATIENT.isin(ids)]
imm = imm.drop_duplicates(["PATIENT", "ENCOUNTER", "CODE"])          # regla IMM-06

con = leer("conditions_p*.csv")
con["fecha"] = pd.to_datetime(con.START)
con = con[(con.fecha >= VI) & (con.fecha <= VF) & con.PATIENT.isin(ids) & con.DESCRIPTION.str.strip().str.endswith("(disorder)")].copy()
cat = pd.read_csv(P / "catalogo_condiciones.csv")[["descripcion_snomed", "categoria"]]
con = con.merge(cat, left_on="DESCRIPTION", right_on="descripcion_snomed", how="left")
con["activa"] = con.STOP.isna().astype(int)

# --- D1: serie mensual de encuentros --------------------------------------------------
serie = enc.groupby(enc.fecha.dt.to_period("M").dt.to_timestamp()).size().rename("y").reset_index().rename(columns={"fecha": "ds"})
serie.to_csv(SAL / "serie_mensual.csv", index=False)

# --- D2: riesgo cardiometabólico nuevo 2022-2026 (features hasta 2021-12-31) -----------
card = "Cardiometabólica y renal"
e0 = enc[enc.fecha <= CORTE]
f = pd.DataFrame({"pid": pac.pid}).set_index("pid")
f["n_encuentros"] = e0.groupby("PATIENT").size()
f["costo_total"] = e0.groupby("PATIENT").costo.sum()
f["n_urgencias"] = e0[e0.clase.isin(["emergency", "urgentcare"])].groupby("PATIENT").size()
f["n_preventivos"] = e0[e0.clase == "wellness"].groupby("PATIENT").size()
f["n_vacunas"] = imm[imm.fecha <= CORTE].groupby("PATIENT").size()
c0 = con[con.fecha <= CORTE]
f["n_dx_previos"] = c0.groupby("PATIENT").size()
f["card_previo"] = c0[c0.categoria == card].groupby("PATIENT").size().gt(0).astype(int)
f["y_cardiometabolico_nuevo"] = con[(con.categoria == card) & (con.fecha >= "2022-01-01")].groupby("PATIENT").size().gt(0).astype(int)
f = f.fillna(0).reset_index().merge(pac[["pid", "sexo", "raza", "etnia", "estado_civil", "nac", "def"]], on="pid")
f = f[(f.nac <= CORTE) & (f["def"].isna() | (f["def"] > CORTE)) & (f.card_previo == 0)].copy()
f["edad_2021"] = edad(f.nac, CORTE)
cols = ["paciente_id", "sexo", "raza", "etnia", "estado_civil", "edad_2021", "n_encuentros", "costo_total", "n_urgencias",
        "n_preventivos", "n_vacunas", "n_dx_previos", "y_cardiometabolico_nuevo"]
f[["pid"] + cols[1:]].rename(columns={"pid": "paciente_id"}).to_csv(SAL / "paciente_riesgo.csv", index=False)

# --- D3: perfil de uso por paciente (toda la ventana) -----------------------------------
g = pd.DataFrame({"pid": pac.pid}).set_index("pid")
g["n_encuentros"] = enc.groupby("PATIENT").size()
g["costo_total"] = enc.groupby("PATIENT").costo.sum()
g["n_urgencias"] = enc[enc.clase.isin(["emergency", "urgentcare"])].groupby("PATIENT").size()
g["n_preventivos"] = enc[enc.clase == "wellness"].groupby("PATIENT").size()
g["n_vacunas"] = imm.groupby("PATIENT").size()
g["n_diagnosticos"] = con.groupby("PATIENT").size()
g["n_dx_activos"] = con.groupby("PATIENT").activa.sum()
g["n_categorias"] = con.groupby("PATIENT").categoria.nunique()
g = g[g.n_encuentros.notna()].fillna(0).reset_index().merge(pac[["pid", "sexo", "nac", "def"]], on="pid")
fin = g["def"].fillna(VF)
g["edad"] = edad(g.nac, fin)
g["esta_fallecido"] = g["def"].notna().astype(int)
cols = ["paciente_id", "sexo", "edad", "esta_fallecido", "n_encuentros", "costo_total", "n_urgencias", "n_preventivos",
        "n_vacunas", "n_diagnosticos", "n_dx_activos", "n_categorias"]
g[["pid"] + cols[1:]].rename(columns={"pid": "paciente_id"}).to_csv(SAL / "paciente_perfil.csv", index=False)

print("serie_mensual:", len(serie), "meses, total", int(serie.y.sum()))
print("paciente_riesgo:", len(f), "pacientes; positivos", int(f.y_cardiometabolico_nuevo.sum()), "; costo_total", round(f.costo_total.sum(), 2))
print("paciente_perfil:", len(g), "pacientes; total encuentros", int(g.n_encuentros.sum()), "; costo", round(g.costo_total.sum(), 2))
