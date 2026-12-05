# Datos originales (raw)

Los datos clínicos se generaron con **Synthea™** (MITRE Corporation), un
generador de pacientes sintéticos. No son datos de personas reales.

- Software: Synthea, licencia Apache 2.0. https://github.com/synthetichealth/synthea
- Datos que genera: sintéticos, sin información de personas reales.
- Versión usada: `synthea-with-dependencies.jar` de la versión `master-branch-latest`,
  descargada el 05/12/2026.
- Parámetros de generación:

```
java -jar synthea-with-dependencies.jar -p 4000 -s 42 -r 20261130 \
     --exporter.years_of_history=10 --exporter.csv.export=true \
     --exporter.fhir.export=false Massachusetts
```

Resultado: 4 606 pacientes, 268 392 encuentros, 165 800 condiciones y 66 589 vacunas.

## Por qué los originales no están en el repositorio

1. Pesan unos 3,5 GB (tablas que el proyecto no usa, como observaciones o reclamos).
2. Incluyen columnas con datos personales sintéticos (SSN, pasaporte, nombres,
   direcciones). El enunciado exige eliminarlas antes de cargar al DW.
3. Synthea usa la fecha del reloj al generar, por lo que volver a ejecutarlo
   produce datos distintos aunque se use la misma semilla.

Por eso el repositorio guarda los datos **ya anonimizados** en `data/processed/`,
que son los que se cargan a Bronce. El script `data/00_preparar_datos.py` muestra
exactamente qué columnas se descartaron.

## Referencia (APA 7)

Walonoski, J., Kramer, M., Nichols, J., Quina, A., Moesel, C., Hall, D., Duffett, C.,
Dube, K., Gallagher, T., & McLachlan, S. (2018). Synthea: An approach, method, and
software mechanism for generating synthetic patients and the synthetic electronic
health care record. *Journal of the American Medical Informatics Association, 25*(3),
230–238. https://doi.org/10.1093/jamia/ocx079
