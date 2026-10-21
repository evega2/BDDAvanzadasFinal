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
│   ├── 04_procedimientos.sql  15 stored procedures
│   └── 05_vistas.sql          15 vistas: 4 que leen las páginas y 11 de consulta
├── templates/                 15 plantillas (cada una trae su barra de navegación y sus mensajes)
└── static/
    ├── css/estilo.css
    └── js/validaciones.js
```

## Módulos

- **Pacientes, terapeutas y sesiones:** el CRUD completo de cada uno (registrar, listar, ver detalle,
  editar y dar de baja). Ningún registro se borra: la baja es lógica (paciente o terapeuta
  `inactivo`, sesión `cancelada`), así el historial se conserva.
- **Consultas** (solo administrador): los 7 tipos de JOIN, agregaciones, 2 subconsultas, una CTE y
  funciones de ventana. Cada una es una vista.

## Cómo se reparte la lógica

- **Modificar datos:** siempre con un stored procedure (`CALL` + `commit`). Las reglas de negocio
  están en el SP y, si no se cumplen, el SP lanza `RAISE EXCEPTION`; Flask hace `rollback` y muestra
  el mensaje. Todo pasa por la función `ejecutar()` de `app.py`.
- **Leer con parámetros** (búsqueda, filtros o un registro por id): stored procedure con refcursor,
  como en clase (`CALL sp_obtenerpaciente(%s, NULL)` + `FETCH ALL FROM cursor_paciente`).
- **Leer listas fijas:** `SELECT` a una vista (`v_indicadores`, `v_terapeutas`,
  `v_pacientes_terapeuta`, `v_sesiones_paciente`).

## Usuarios y roles

| Rol | Usuario de prueba | Puede |
|---|---|---|
| administrador | `admin` | todo |
| recepcion | `recepcion` | pacientes y sesiones; ve a los terapeutas pero no los modifica |
| terapeuta | `preyes1`, `sgarcia2`, ... | consulta pacientes y sesiones; en la agenda solo ve las suyas y solo cambia el estado de las suyas |

Los permisos se revisan en el servidor (`revisar_acceso` en cada ruta), no solo en los menús.

Todos los usuarios de prueba tienen la misma contraseña, que se comparte por separado con el
equipo (en `03_datos.sql` solo está su hash). `mgarcia12` está desactivado a propósito y no puede
entrar.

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

Los procedimientos, las vistas y los datos cambiaron, así que hay que recrear la base:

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
4. Pon la zona horaria de México en la base (en la VM lo hace el 01, pero en Cloud SQL no se usa).
   Desde la VM, conectado como `postgres`:

   ```bash
   psql -h <IP de Cloud SQL> -U postgres -d postgres -c "ALTER DATABASE terapia SET timezone TO 'America/Monterrey'"
   ```

   Sin esto Cloud SQL usa UTC (6 horas adelante) y las sesiones de hoy pueden salir como "en el pasado".
5. Desde la VM carga los scripts 02 a 05 con `psql -h <IP de Cloud SQL> -U terapia_user -d terapia -f ...`
   (el 01 no se usa: el usuario y la base se crean en la consola).
6. En `alma.env` cambia `DB_HOST` por la IP de Cloud SQL.

## Datos de prueba

`03_datos.sql` no trae los id: los asigna `IDENTITY`, así que solo funciona en una base vacía.
Las fechas de las sesiones se generaron el 18/10/2026: las de "hoy" y "próximas" se van quedando
en el pasado conforme pasan los días.
