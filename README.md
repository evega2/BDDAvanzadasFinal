# ALMA - Seguimiento terapéutico

Proyecto final de Bases de Datos Avanzadas.

**Página:** http://34.51.83.232:5000
**Repositorio:** https://github.com/evega2/BDDAvanzadasFinal
**Video YT** https://youtu.be/w6KDeJCo0wc

admin - administrador |
recepcion - recepción |
preyes1 - terapeuta |
sgarcia2 - terapeuta

## Qué hace

Sistema web para dar seguimiento a pacientes de terapia: registro de pacientes y terapeutas,
agenda de sesiones, plan con objetivos, cuestionarios, bitácora emocional, nota de sesión
(SOAP), tablero con gráficas y reportes en CSV.

## Tecnologías

- Flask y Jinja2
- PostgreSQL en Cloud SQL (tablas, procedimientos, funciones, vistas y triggers)
- MongoDB en la VM (cuestionarios, bitácoras emocionales y notas)
- Highcharts para las gráficas
- VM de Google Cloud (Compute Engine)

## Archivos

- `app.py`: la aplicación
- `sql/`: scripts de la base, en orden (02 tablas, 03 datos, 04 procedimientos, 05 vistas,
  06 fechas, 07 triggers, 08 pruebas)
- `mongo/datos.js`: datos de MongoDB
- `templates/` y `static/`: páginas, estilos y JavaScript
- `respaldo.sh`: respaldo de las dos bases
- `pruebas_app.py`: pruebas de la aplicación

## Instalación

1. Copiar `alma.env.ejemplo` como `alma.env`, poner los datos y cargarlo con `source alma.env`.
2. Cargar los scripts de `sql/` del 02 al 07 con `psql`, en orden.
3. Cargar MongoDB: `mongosh alma mongo/datos.js`
4. Arrancar: `flask run --host=0.0.0.0`

## Pruebas y respaldo