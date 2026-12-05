# Guía de trabajo del equipo (Z1)

Regla: **cada integrante hace sus commits con su propia cuenta de GitHub** en este mismo repositorio.
Nadie commitea con la cuenta de otro. El uso de IA se declara en el Anexo B del informe.

## Reparto (borrador, ajustar con nombres reales)
| Integrante | Parte técnica | Partes del informe / slides |
|---|---|---|
| Miembro 1 (Beimar) | Repo, Bronce, Plata, control y bitácora ETL | Arquitectura, ETL, bitácora |
| Miembro 2 | Oro (modelo estrella, carga, diccionario) y consultas SQL | Modelo dimensional, consultas |
| Miembro 3 | Minería (Prophet, ARIMA, 2 algoritmos) y Power BI | Minería, tablero, conclusiones |

## Flujo para cada integrante
1. Beimar agrega a los otros dos como colaboradores (GitHub > Settings > Collaborators).
2. `git clone https://github.com/Beimar781/INF432_PF_GZ1.git`
3. Configurar su identidad: `git config user.name "Su Nombre"` y `git config user.email "su-correo-de-github"`.
4. Copiar los archivos de su paquete (carpeta `entrega_miembros/miembroN/`, que Beimar le pasa) a las rutas indicadas en su `LEEME.txt`.
5. **Leer y ejecutar su parte** (es lo que defenderá oralmente), luego: `git add .`, `git commit -m "mensaje propio"`, `git pull --rebase`, `git push`.
6. Varios commits pequeños por persona (uno por script o documento), no uno solo al final.
