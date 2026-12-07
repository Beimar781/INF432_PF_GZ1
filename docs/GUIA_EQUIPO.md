# Guía de trabajo del equipo (Z1)

Regla: **cada integrante hace sus commits con su propia cuenta de GitHub** en este mismo repositorio.
Nadie commitea con la cuenta de otro. El repositorio refleja el reparto por capas: Bronce y minería (Beimar), Plata (Fernando) y Oro (Miguel). Los demás archivos (consultas, Power BI, informe, bitácora y diapositivas) son trabajo conjunto y los sube Beimar, dueño del repositorio. El uso de IA se declara en el Anexo B del informe.

## Reparto
| Integrante | Parte técnica | Partes del informe / slides |
|---|---|---|
| Beimar Rios Benavides (217042414) | Repo, datos anonimizados, base, control, capa Bronce; minería: Prophet, ARIMA, árbol y k-means | Secciones 3, 7 y 9 · diapositivas de minería |
| Luis Fernando Buceta Pesoa (217060021) | Capa Plata (DDL, carga y validación) | Secciones 5.1-5.2, 6 y 8 · diapositivas de Plata y consultas |
| Miguel Angel Quisbert Aruquipa (217040871) | Capa Oro (estrella, carga, diccionario) | Secciones 1, 2, 4, 5.3 y 10 · bitácora · diapositivas generales |

## Flujo para cada integrante
1. Beimar agrega a los otros dos como colaboradores (GitHub > Settings > Collaborators).
2. `git clone https://github.com/Beimar781/INF432_PF_GZ1.git`
3. Configurar su identidad: `git config user.name "Su Nombre"` y `git config user.email "su-correo-de-github"`.
4. Copiar los archivos de su paquete (carpeta `paquetes_miembros/<nombre>/`, que Beimar le pasa) a las rutas indicadas en su `LEEME.txt`.
5. **Leer y ejecutar su parte** (es lo que defenderá oralmente), luego: `git add .`, `git commit -m "mensaje propio"`, `git pull --rebase`, `git push`.
6. Varios commits pequeños por persona (uno por script o documento), no uno solo al final.

7. Beimar, al final, sube consultas, Power BI, informe, bitácora y diapositivas, actualiza README y guía y crea la etiqueta final: `git tag entrega-final` y `git push origin entrega-final`.
