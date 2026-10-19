# ALMA - Seguimiento terapéutico (Proyecto Final, Parcial 2)

Aplicación Flask + PostgreSQL con el mismo estilo de App06: stored procedures con refcursor,
`conectar()`, plantillas Jinja con `navbar.html` incluida y estilos en `static/css/estilo.css`.

## Estructura

```
ProyectoFinal/
├── app.py                     rutas de Flask
├── sql/
│   ├── 01_crear_bd.sql        rol terapia_user y base terapia (como postgres)
│   ├── 02_tablas.sql          10 tablas con sus restricciones y 3 catálogos de texto
│   ├── 03_datos.sql           datos ficticios (generados)
│   ├── 04_procedimientos.sql  2 funciones, 6 vistas y 48 stored procedures
│   ├── 05_actualizacion_clase.sql  solo para bases cargadas con la versión anterior
│   └── generar_datos.py       vuelve a generar 03_datos.sql
├── templates/                 14 plantillas (cada una trae su barra de navegación y su pie)
└── static/css/estilo.css
```

## Instalación en la VM

1. Sube `ProyectoFinal.tar.gz` con UPLOAD FILE del SSH-in-browser (queda en `~`) y extráelo
   en `~/Proyectos`:

   ```bash
   mv ~/ProyectoFinal.tar.gz ~/Proyectos/
   cd ~/Proyectos
   tar -xzf ProyectoFinal.tar.gz
   ls ProyectoFinal
   ```

2. Crea el rol y la base (una sola vez, como superusuario). Se usa `<` y no `-f` porque el
   usuario postgres no puede leer archivos de tu home:

   ```bash
   cd ~/Proyectos/ProyectoFinal/sql
   sudo -u postgres psql < 01_crear_bd.sql
   ```

3. Crea las tablas, carga los datos y los procedimientos, en ese orden:

   ```bash
   psql -U terapia_user -d terapia -f 02_tablas.sql
   psql -U terapia_user -d terapia -f 03_datos.sql
   psql -U terapia_user -d terapia -f 04_procedimientos.sql
   ```

   La contraseña es `terapia2026` (está en `01_crear_bd.sql` y en `app.py`; si la cambias,
   cámbiala en los dos). Si `psql` dice `Peer authentication failed`, agrega `-h localhost`.

4. Prueba un procedimiento en psql:

   ```sql
   BEGIN;
   CALL sp_pendsesiones(NULL);
   FETCH ALL FROM cursor_pendsesiones;
   COMMIT;
   ```

5. Arranca la aplicación:

   ```bash
   cd ~/Proyectos/ProyectoFinal
   export FLASK_APP=app.py
   flask run --host=0.0.0.0
   ```

   y abre `http://<IP externa de la VM>:5000`.

## Actualizar una instalación anterior

Si la base ya estaba cargada, no hace falta recrearla. Sube el nuevo `ProyectoFinal.tar.gz`,
extráelo encima del anterior, borra los procedimientos anteriores y vuelve a cargar los nuevos:

```bash
cd ~/Proyectos/ProyectoFinal/sql
psql -U terapia_user -d terapia -f 05_actualizacion_clase.sql
psql -U terapia_user -d terapia -f 04_procedimientos.sql
```

`05_actualizacion_clase.sql` crea las tablas de catálogo (`etiquetas`, `dias_semana`, `meses`) y
no modifica los datos. Si en tu VM sobra la carpeta vieja, borra también `templates/navbar.html`
y `templates/footer.html` (ya no se usan).

Después reinicia Flask (Ctrl+C y `flask run --host=0.0.0.0`): sin reiniciar, Flask sigue usando
las plantillas viejas.

## Volver a empezar con la base limpia

`03_datos.sql` no trae los id: los asigna `IDENTITY`, así que solo funciona en una base vacía.

```bash
sudo -u postgres psql -c "DROP DATABASE terapia" -c "DROP ROLE terapia_user"
```

y repite los pasos 2 y 3. Para otros datos, cambia `random.seed(2026)` en
`generar_datos.py` y corre `python3 generar_datos.py` dentro de `sql/`.

## Alcance de esta entrega

Incluido: pacientes (alta, edición, borrado protegido, expediente), terapeutas, asignaciones,
planes, objetivos con avance, acuerdos de sesión, sesiones con cambio de estado y bloqueo de sesiones cerradas, y
la detección de pendientes en la página principal.

Fuera de esta entrega (aún no se ve en clase): MongoDB (cuestionarios, bitácoras, notas y
resúmenes), inicio de sesión y roles, cifrado, triggers de auditoría y gráficas con Highcharts.
