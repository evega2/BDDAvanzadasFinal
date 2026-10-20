# ALMA - Seguimiento terapéutico (Proyecto Final)

Aplicación Flask + PostgreSQL con el estilo de clase:
stored procedures con refcursor, `conectar()`, plantillas Jinja y estilos en `static/css/estilo.css`.

## Estructura

```
ProyectoFinal/
├── app.py                     rutas de Flask, login, roles y manejo de errores
├── alma.env.ejemplo           variables de entorno (copiar como alma.env)
├── sql/
│   ├── 01_crear_bd.sql        rol terapia_user y base terapia (como postgres)
│   ├── 02_tablas.sql          26 tablas: 14 principales, 10 catálogos y 2 de fechas en español
│   ├── 03_datos.sql           datos ficticios, incluidos los usuarios de prueba
│   ├── 04_procedimientos.sql  10 funciones y 23 stored procedures (todo lo que modifica datos)
│   └── 05_vistas.sql          35 vistas: 16 que lee la app, 6 de pendientes y 13 de consulta
├── templates/                 23 plantillas (cada una trae su barra de navegación, sus mensajes y su pie)
└── static/
    ├── css/estilo.css
    └── js/validaciones.js
```

## Cómo se reparte la lógica

- **Stored procedures (23):** todo lo que modifica datos (altas, ediciones, bajas, cambios de estado,
  contraseñas), con sus reglas de negocio y `RAISE EXCEPTION`. Además `sp_login`,
  `sp_obtenerpacientes` (búsqueda) y `sp_resumeninicio` (indicadores) como ejemplo del patrón
  de clase con refcursor.
- **Vistas (35):** todo lo que solo se muestra. Flask las lee con `SELECT ... FROM v_... WHERE ...`;
  para filtrar por terapeuta usa `id_terapeuta = COALESCE(%s, id_terapeuta)`, que con NULL no filtra.
- **Funciones (10):** cálculos que usan los SP y las vistas (avance, adherencia, permisos, traslapes).

## Usuarios y roles

| Rol | Usuario de prueba | Puede |
|---|---|---|
| administrador | `admin` | todo |
| recepcion | `recepcion` | pacientes, casos, agenda y ver terapeutas; no ve la parte clínica ni cierra sesiones |
| terapeuta | `preyes1`, `sgarcia2`, ... | solo sus pacientes, casos, planes y sesiones |
| auditor | `auditor` | consultas y bitácora |

Todos los usuarios de prueba tienen la misma contraseña, que se comparte por separado con el
equipo (en `03_datos.sql` solo está su hash). Después de entrar, cada quien puede cambiarla con
un clic en su nombre de usuario, y el administrador puede ponerle una nueva a cualquiera desde
**Usuarios**. `mgarcia12` está desactivado a propósito y no puede entrar.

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

4. Carga los scripts en este orden:

   ```bash
   export PGPASSWORD=$DB_PASSWORD
   psql -U terapia_user -d terapia -f 02_tablas.sql
   psql -U terapia_user -d terapia -f 03_datos.sql
   psql -U terapia_user -d terapia -f 04_procedimientos.sql
   psql -U terapia_user -d terapia -f 05_vistas.sql
   ```

5. Arranca la aplicación:

   ```bash
   cd ~/Proyectos/ProyectoFinal
   export FLASK_APP=app.py
   flask run --host=0.0.0.0
   ```

   y abre `http://<IP externa de la VM>:5000`. Si falta `DB_PASSWORD` o `SECRET_KEY`, Flask no
   arranca (`KeyError`): te faltó `source alma.env`.

## Pasar de la versión anterior

Las tablas cambiaron (ahora son 26), así que hay que recrear la base:

```bash
sudo -u postgres psql -c "DROP DATABASE terapia" -c "DROP ROLE terapia_user"
```

y repetir los pasos 2 a 4. Borra también la carpeta vieja del proyecto antes de extraer la nueva.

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
4. Desde la VM carga los scripts 02 a 05 con `psql -h <IP de Cloud SQL> -U terapia_user -d terapia -f ...`
   (el 01 no se usa: el usuario y la base se crean en la consola).
5. En `alma.env` cambia `DB_HOST` por la IP de Cloud SQL.

## Datos de prueba

`03_datos.sql` no trae los id: los asigna `IDENTITY`, así que solo funciona en una base vacía.
Las fechas de las sesiones se generaron el 18/10/2026: las de "hoy" y "próximas" se van quedando
en el pasado conforme pasan los días.
