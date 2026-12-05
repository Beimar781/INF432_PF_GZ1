# Minería de datos (Prophet + ARIMA, árbol de decisión, k-means)

Los notebooks leen **solo la capa Oro** (vistas `gold.vw_mineria_*`, definidas en `sql/mineria/01_vistas_mineria.sql`).
Si no hay conexión a SQL Server usan los extractos CSV de `datos/` (generados con `00_generar_extractos.py` desde esas mismas vistas).
Los resultados vuelven a Oro con `EXEC gold.load_mineria;` (`sql/mineria/03_proc_load_mineria.sql`), desde donde los consume Power BI.

| Notebook | Pregunta de negocio | Técnicas |
|---|---|---|
| `01_D1_series_prophet_arima.ipynb` | ¿Cuántos encuentros esperar por mes? | Prophet y ARIMA (misma serie, misma validación) + referencia estacional ingenua |
| `02_D2_clasificacion_arbol.ipynb` | ¿Quién tiene más riesgo de un diagnóstico cardiometabólico nuevo (2022-2026)? | Árbol de decisión (GridSearchCV, AUC, captura en el 20 % superior) |
| `03_D3_clustering_kmeans.ipynb` | ¿Qué perfiles de uso del servicio existen? | k-means (silueta, codo, estabilidad ARI) + PCA para graficar |

Semilla fija: 42. Instalación: `pip install -r requirements.txt`. Forzar CSV: variable `DW_FORZAR_CSV=1`.

## Hallazgos honestos
- En validación cruzada de origen móvil, la referencia estacional ingenua supera a Prophet y a ARIMA; se reporta tal cual.
- El árbol alcanza AUC ≈ 0,80, dominado por la edad.
- k-means entrega 4 segmentos con silueta modesta; los fallecidos distorsionan el perfil (se documenta).
