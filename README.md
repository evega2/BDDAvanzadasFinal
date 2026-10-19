# ALMA - Seguimiento terapéutico (Proyecto Final)

Aplicación Flask + PostgreSQL con el estilo de clase:
stored procedures con refcursor, `conectar()`, plantillas Jinja y estilos en `static/css/estilo.css`.

## Estructura

```
ProyectoFinal/
├── app.py                     rutas de Flask, login, roles y manejo de errores
├── fijar_contrasenas.py       guarda el hash de la contraseña de los usuarios
├── alma.env.ejemplo           variables de entorno (copiar como alma.env)
├── sql/
│   ├── 01_crear_bd.sql        rol terapia_user y base terapia (como postgres)
│   ├── 02_tablas.sql          26 tablas: 14 principales, 10 catálogos y 2 de fechas en español
│   ├── 03_datos.sql           datos ficticios (generados)
│   ├── 04_procedimientos.sql  7 funciones, 6 vistas de pendientes y 69 stored procedures
│   ├── 05_vistas.sql          13 vistas de consulta (JOINs, subconsultas, CTE, ventanas)
│   ├── 06_triggers.sql        7 triggers: bitácora, bloqueo de sesión cerrada, historial
│   └── generar_datos.py       vuelve a generar 03_datos.sql
├── templates/                 23 plantillas (cada una trae su barra de navegación, sus mensajes y su pie)
└── static/
    ├── css/estilo.css
    └── js/validaciones.js
```

## Usuarios y roles

| Rol | Usuario de prueba | Puede |
|---|---|---|
| administrador | `admin` | todo |
| recepcion | `recepcion` | pacientes, casos, agenda y ver terapeutas; no ve la parte clínica ni cierra sesiones |
| terapeuta | `preyes1`, `sgarcia2`, ... | solo sus pacientes, casos, planes y sesiones |
| auditor | `auditor` | consultas y bitácora |

Los datos de prueba no traen contraseñas: nadie entra hasta correr `fijar_contrasenas.py`.

## Instalación en la VM

1. Sube `ProyectoFinal.tar.gz` con UPLOAD FILE del SSH-in-browser y extráelo en `~/Proyectos`:

   ```bash
   mv ~/ProyectoFinal.tar.gz ~/Proyectos/
   cd ~/Proyectos
   tar -xzf ProyectoFinal.tar.gz
   ```

2. Crea tu archivo de variables y cárgalo. Elige una contraseña nueva para la base
   (`terapia2026` ya quedó publicada en el historial de git) y genera la `SECRET_KEY`:

   ```bash
   cd ~/Proyectos/ProyectoFinal
   cp alma.env.ejemplo alma.env
   python3 -c "import secrets; print(secrets.token_hex(32))"
   nano alma.env
   source alma.env
   ```

   `source alma.env` se repite cada vez que abres una terminal nueva.

3. Crea el rol y la base. La contraseña sale de la variable, no está escrita en ningún archivo:

   ```bash
   cd ~/Proyectos/ProyectoFinal/sql
   sudo -u postgres psql -v clave="$DB_PASSWORD" < 01_crear_bd.sql
   ```

4. Carga los scripts en este orden (los triggers van al final para que la carga de datos no
   llene la bitácora):

   ```bash
   export PGPASSWORD=$DB_PASSWORD
   psql -U terapia_user -d terapia -f 02_tablas.sql
   psql -U terapia_user -d terapia -f 03_datos.sql
   psql -U terapia_user -d terapia -f 04_procedimientos.sql
   psql -U terapia_user -d terapia -f 05_vistas.sql
   psql -U terapia_user -d terapia -f 06_triggers.sql
   ```

5. Fija las contraseñas de los usuarios (pide la contraseña sin mostrarla):

   ```bash
   cd ~/Proyectos/ProyectoFinal
   python3 fijar_contrasenas.py            # todos los usuarios
   python3 fijar_contrasenas.py admin      # solo uno
   ```

6. Arranca la aplicación:

   ```bash
   export FLASK_APP=app.py
   flask run --host=0.0.0.0
   ```

   y abre `http://<IP externa de la VM>:5000`. Si falta `DB_PASSWORD` o `SECRET_KEY`, Flask no
   arranca (`KeyError`): te faltó `source alma.env`.

## Pasar de la versión anterior

Las tablas cambiaron (26 en lugar de 13), así que hay que recrear la base:

```bash
sudo -u postgres psql -c "DROP DATABASE terapia" -c "DROP ROLE terapia_user"
```

y repetir los pasos 2 a 5. Borra también la carpeta vieja del proyecto antes de extraer la nueva.

## MongoDB (pendiente)

MongoDB no se evalúa en esta entrega; se integrará cuando se vea en clase (cuestionarios,
bitácoras emocionales, notas y resúmenes de sesión).

## Cambiar la contraseña de la base

Si la base ya existe y solo quieres cambiar la contraseña publicada:

```bash
sudo -u postgres psql -c "ALTER ROLE terapia_user WITH PASSWORD 'nueva-contrasena'"
```

y pon la misma en `DB_PASSWORD` dentro de `alma.env`. Borrar la contraseña del historial de git
no basta: cualquiera que ya clonó el repositorio la tiene, por eso hay que cambiarla.

## Cloud SQL (pendiente)

1. En la consola de GCP crea una instancia de Cloud SQL para PostgreSQL 16 en la misma región
   que la VM.
2. En la instancia: crea el usuario `terapia_user` (con contraseña nueva) y la base `terapia`.
3. En Conexiones > Redes, autoriza la IP externa de la VM (o usa IP privada en la misma VPC).
4. Desde la VM carga los scripts 02 a 06 con `psql -h <IP de Cloud SQL> -U terapia_user -d terapia -f ...`
   (el 01 no se usa: el usuario y la base se crean en la consola).
5. En `alma.env` cambia `DB_HOST` por la IP de Cloud SQL y vuelve a correr `fijar_contrasenas.py`.

## Volver a generar los datos

`03_datos.sql` no trae los id: los asigna `IDENTITY`, así que solo funciona en una base vacía.
Para otros datos, cambia `random.seed(2026)` en `generar_datos.py` y corre
`python3 generar_datos.py` dentro de `sql/`. Las fechas se calculan a partir del día en que se
genera el archivo.
