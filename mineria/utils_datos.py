"""Acceso a datos para los notebooks de minería.

Los notebooks leen SOLO vistas de la capa Oro (gold.vw_mineria_*).
- Si hay conexión a SQL Server (pyodbc + driver ODBC), se consulta Oro directamente.
- Si no, se usa el extracto CSV de la carpeta datos/ (generado con la misma lógica que
  las vistas y verificado contra Oro; ver README de mineria/).
Variables de entorno opcionales: DW_SERVER (por defecto localhost), DW_DATABASE (DW_Salud),
DW_FORZAR_CSV=1 para no intentar la conexión.
"""
import os
from pathlib import Path

import pandas as pd

SEED = 42
RAIZ = Path(__file__).resolve().parent
DATOS = RAIZ / "datos"
RESULTADOS = RAIZ / "resultados"
FIGURAS = RAIZ / "figuras"
for _p in (DATOS, RESULTADOS, FIGURAS):
    _p.mkdir(exist_ok=True)

FUENTE_USADA = {}


def _conectar():
    import pyodbc  # noqa: WPS433

    server = os.environ.get("DW_SERVER", "localhost")
    db = os.environ.get("DW_DATABASE", "DW_Salud")
    drivers = [d for d in pyodbc.drivers() if "SQL Server" in d]
    if not drivers:
        raise RuntimeError("sin driver ODBC de SQL Server")
    driver = sorted(drivers)[-1]
    cadena = (f"DRIVER={{{driver}}};SERVER={server};DATABASE={db};"
              "Trusted_Connection=yes;TrustServerCertificate=yes;")
    return pyodbc.connect(cadena, timeout=5)


def leer_vista(vista: str, csv: str) -> pd.DataFrame:
    """Lee gold.<vista> desde SQL Server o, si no hay conexión, datos/<csv>."""
    if not os.environ.get("DW_FORZAR_CSV"):
        try:
            with _conectar() as cn:
                df = pd.read_sql(f"SELECT * FROM gold.{vista}", cn)
            FUENTE_USADA[vista] = "SQL Server (Oro)"
            return df
        except Exception as e:  # noqa: BLE001
            FUENTE_USADA[vista] = f"CSV (sin conexión a SQL Server: {type(e).__name__})"
    else:
        FUENTE_USADA[vista] = "CSV (forzado)"
    return pd.read_csv(DATOS / csv)
