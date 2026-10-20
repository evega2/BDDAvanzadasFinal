from flask import Flask, request, render_template, redirect, url_for, session, flash
from werkzeug.security import check_password_hash
from datetime import date
import os
import psycopg

app = Flask(__name__)

# configuracion: todo sale de variables de entorno (ver alma.env.ejemplo).
# DB_PASSWORD y SECRET_KEY no tienen valor por defecto: si faltan, la app no arranca.
DB_HOST = os.environ.get('DB_HOST', 'localhost')
DB_NAME = os.environ.get('DB_NAME', 'terapia')
DB_USER = os.environ.get('DB_USER', 'terapia_user')
DB_PASSWORD = os.environ['DB_PASSWORD']
app.secret_key = os.environ['SECRET_KEY']


def conectar():
  return psycopg.connect(
    host=DB_HOST,
    dbname=DB_NAME,
    user=DB_USER,
    password=DB_PASSWORD
  )


# =====================================================================
# Inicio de sesion, roles y manejo de errores
# =====================================================================

# Revisa que haya una sesion iniciada y, si se dan roles, que el usuario tenga uno de ellos.
# Regresa la redireccion que toca, o None si puede pasar.
# Cada ruta privada empieza con:
#   acceso = revisar_acceso(['administrador', 'recepcion'])     ([] = cualquier usuario)
#   if acceso:
#     return acceso
def revisar_acceso(roles):
  if 'id_usuario' not in session:
    flash('Inicia sesión para continuar.', 'aviso')
    return redirect(url_for('login'))
  if roles and session['rol'] not in roles:
    flash('Tu usuario no tiene acceso a esa sección.', 'error')
    return redirect(url_for('principal'))
  return None


# Ejecuta un CALL que modifica datos dentro de una transaccion.
# Si todo sale bien hace commit; si el SP lanza un RAISE EXCEPTION (o falla otra cosa)
# hace rollback, asi no queda nada a medias, y muestra el error con flash.
def ejecutar(sql, parametros, mensaje_exito):
  conexion = conectar()
  cur = conexion.cursor()
  try:
    cur.execute(sql, parametros)
    conexion.commit()
    flash(mensaje_exito, 'exito')
    exito = True
  except psycopg.Error as e:
    conexion.rollback()
    flash('No se guardó: ' + str(e.diag.message_primary), 'error')
    exito = False
  cur.close()
  conexion.close()
  return exito


# Si PostgreSQL no responde se muestra una pagina de error en lugar del error de Python
@app.errorhandler(psycopg.OperationalError)
def sin_conexion(error):
  return render_template('error.html', Titulo='Sin conexión con la base de datos',
                         Mensaje='Revisa que PostgreSQL esté encendido y que las variables DB_* sean correctas.'), 503


# Pagina de error cuando el registro que se pide no existe
def no_encontrado():
  return render_template('error.html', Titulo='Página no encontrada',
                         Mensaje='La dirección no existe o el registro fue eliminado.'), 404


@app.route('/login', methods=['GET', 'POST'])
def login():
  if request.method == 'GET':
    return render_template('login.html', Usuario='')

  usuario = request.form['usuario'].strip()
  contrasena = request.form['contrasena']

  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_login(%s, NULL)", (usuario,))
  cur.execute("FETCH ALL FROM cursor_login")
  Datos = cur.fetchone()
  cur.close()
  conexion.close()

  # Datos: [0] id, [1] hash, [2] rol, [3] id_terapeuta, [4] activo
  # La contraseña nunca se guarda: se compara contra el hash con check_password_hash
  if Datos is None or not Datos[4] or not check_password_hash(Datos[1], contrasena):
    flash('Usuario o contraseña incorrectos, o el usuario está desactivado.', 'error')
    return render_template('login.html', Usuario=usuario)

  session['id_usuario'] = Datos[0]
  session['usuario'] = usuario
  session['rol'] = Datos[2]
  session['id_terapeuta'] = Datos[3]
  return redirect(url_for('principal'))


@app.route('/logout', methods=['POST'])
def logout():
  session.clear()
  flash('Sesión cerrada.', 'exito')
  return redirect(url_for('login'))


# =====================================================================
# Validaciones del lado del servidor (el navegador tambien valida con
# static/js/validaciones.js, pero eso se puede saltar)
# =====================================================================
# Un telefono tiene de 7 a 20 caracteres: digitos, espacios, +, - y parentesis
def telefono_valido(telefono):
  if len(telefono) < 7 or len(telefono) > 20:
    return False
  for caracter in telefono:
    if caracter not in '0123456789 +()-':
      return False
  return True


# Un email es algo@algo.algo, sin espacios
def email_valido(email):
  if ' ' in email or email.count('@') != 1:
    return False
  usuario, dominio = email.split('@')
  return usuario != '' and '.' in dominio and not dominio.startswith('.') and not dominio.endswith('.')


def validar_contacto(errores, email, telefono):
  if email and not email_valido(email):
    errores.append('El email no tiene un formato válido.')
  if telefono and not telefono_valido(telefono):
    errores.append('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).')


def validar_paciente(formulario):
  errores = []
  if not formulario['nombres'].strip() or not formulario['apellidos'].strip():
    errores.append('Nombres y apellidos son obligatorios.')
  try:
    nacimiento = date.fromisoformat(formulario['fecha_nacimiento'])
    if nacimiento > date.today():
      errores.append('La fecha de nacimiento no puede ser futura.')
  except ValueError:
    errores.append('La fecha de nacimiento no es válida.')
  validar_contacto(errores, formulario['email'], formulario['telefono'])
  if formulario['telefono_emergencia'] and not telefono_valido(formulario['telefono_emergencia']):
    errores.append('El teléfono de emergencia no tiene un formato válido.')
  if not formulario['id_terapeuta'].isdigit():
    errores.append('Elige un terapeuta.')
  return errores


def validar_terapeuta(formulario):
  errores = []
  if not formulario['nombres'].strip() or not formulario['apellidos'].strip():
    errores.append('Nombres y apellidos son obligatorios.')
  if not formulario['cedula_profesional'].strip():
    errores.append('La cédula profesional es obligatoria.')
  validar_contacto(errores, formulario['email'], formulario['telefono'])
  return errores


def mostrar_errores(errores):
  for error in errores:
    flash(error, 'error')


# =====================================================================
# Listas para los <select> de los formularios
# =====================================================================
def obtener_terapeutas_activos():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT id_terapeuta, nombre_completo, area FROM v_terapeutas WHERE estado = 'activo'")
  Terapeutas = cur.fetchall()
  cur.close()
  conexion.close()
  return Terapeutas


def obtener_areas():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT id_area, nombre FROM areas ORDER BY nombre")
  Areas = cur.fetchall()
  cur.close()
  conexion.close()
  return Areas


def obtener_modalidades():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT valor, texto FROM modalidades ORDER BY texto")
  Modalidades = cur.fetchall()
  cur.close()
  conexion.close()
  return Modalidades


def obtener_estados_sesion():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT valor, texto FROM estados_sesion ORDER BY texto")
  Estados = cur.fetchall()
  cur.close()
  conexion.close()
  return Estados


# =====================================================================
# Inicio
# =====================================================================
@app.route('/')
def principal():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_indicadores")
  Indicadores = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('index.html', Indicadores=Indicadores)


# =====================================================================
# Pacientes
# =====================================================================

# Lista de pacientes con busqueda por nombre o codigo y filtro por estado
@app.route('/pacientes')
def pacientes():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  busqueda = request.args.get('q', '').strip()
  estado = request.args.get('estado', '')

  conexion = conectar()
  cur = conexion.cursor()

  # Si no hay busqueda o estado se manda NULL y el SP no filtra
  cur.execute("CALL sp_obtenerpacientes(%s, %s, NULL)", (busqueda or None, estado or None))
  cur.execute("FETCH ALL FROM cursor_pacientes")
  Pacientes = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('registros.html', Pacientes=Pacientes, Busqueda=busqueda, Estado=estado)


# Formulario para registrar un paciente (necesita la lista de terapeutas)
@app.route('/insertar')
def insertar():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  return render_template('insertar.html', Datos={}, Terapeutas=obtener_terapeutas_activos(),
                         TerapeutaElegido=None)


@app.route('/registra', methods=['POST'])
def registra():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  errores = validar_paciente(request.form)
  # el checkbox del consentimiento solo llega en el formulario si se marco
  tratamiento = 'acepta_tratamiento' in request.form
  if not tratamiento:
    errores.append('El paciente debe aceptar el consentimiento de tratamiento.')

  # para que el <select> conserve el terapeuta elegido si hay que regresar al formulario
  elegido = None
  if request.form['id_terapeuta'].isdigit():
    elegido = int(request.form['id_terapeuta'])

  if errores:
    mostrar_errores(errores)
    return render_template('insertar.html', Datos=request.form, Terapeutas=obtener_terapeutas_activos(),
                           TerapeutaElegido=elegido)

  nombres = request.form['nombres'].strip()
  apellidos = request.form['apellidos'].strip()
  fecha_n = request.form['fecha_nacimiento']
  genero = request.form['genero'] or None
  mail = request.form['email'].strip() or None
  tel = request.form['telefono'].strip() or None
  dir = request.form['direccion'].strip() or None
  contacto = request.form['contacto_emergencia'].strip() or None
  tel_emerg = request.form['telefono_emergencia'].strip() or None

  if ejecutar("CALL sp_insertapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, tratamiento, elegido),
              'Paciente registrado.'):
    return redirect(url_for('pacientes'))
  # si el SP rechazo el registro (por ejemplo, un duplicado) se regresa al formulario con los datos
  return render_template('insertar.html', Datos=request.form, Terapeutas=obtener_terapeutas_activos(),
                         TerapeutaElegido=elegido)


# Carga un paciente en el formulario de edicion
@app.route('/editar/<int:id_paciente>', methods=['GET'])
def editar(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_paciente")
  Paciente = cur.fetchone()

  cur.close()
  conexion.close()

  if Paciente is None:
    return no_encontrado()
  # Paciente[10] es el estado: un paciente dado de baja ya no se edita
  if Paciente[10] != 'activo':
    flash('Solo se pueden editar pacientes activos.', 'error')
    return redirect(url_for('expediente', id_paciente=id_paciente))
  return render_template('actualizar.html', Paciente=Paciente, Terapeutas=obtener_terapeutas_activos())


@app.route('/actualizar', methods=['POST'])
def actualizar():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  id_paciente = request.form['id_paciente']

  errores = validar_paciente(request.form)
  if errores:
    mostrar_errores(errores)
    return redirect(url_for('editar', id_paciente=id_paciente))

  nombres = request.form['nombres'].strip()
  apellidos = request.form['apellidos'].strip()
  fecha_n = request.form['fecha_nacimiento']
  genero = request.form['genero'] or None
  mail = request.form['email'].strip() or None
  tel = request.form['telefono'].strip() or None
  dir = request.form['direccion'].strip() or None
  contacto = request.form['contacto_emergencia'].strip() or None
  tel_emerg = request.form['telefono_emergencia'].strip() or None
  terapeuta = request.form['id_terapeuta']

  if ejecutar("CALL sp_actualizapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (id_paciente, nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, terapeuta),
              'Datos del paciente actualizados.'):
    return redirect(url_for('expediente', id_paciente=id_paciente))
  return redirect(url_for('editar', id_paciente=id_paciente))


# Baja logica: el paciente queda inactivo y su historial se conserva
@app.route('/baja_paciente/<int:id_paciente>', methods=['POST'])
def baja_paciente(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  ejecutar("CALL sp_bajapaciente(%s)", (id_paciente,),
           'Paciente dado de baja: se cerró su caso y se cancelaron sus sesiones futuras.')
  return redirect(url_for('pacientes'))


# Expediente: datos del paciente (SP) e historial de sesiones (vista)
@app.route('/expediente/<int:id_paciente>')
def expediente(id_paciente):
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_paciente")
  Paciente = cur.fetchone()

  cur.execute("SELECT * FROM v_sesiones_paciente WHERE id_paciente = %s", (id_paciente,))
  Sesiones = cur.fetchall()

  cur.close()
  conexion.close()

  if Paciente is None:
    return no_encontrado()
  return render_template('expediente.html', Paciente=Paciente, Sesiones=Sesiones)


# =====================================================================
# Terapeutas
# =====================================================================
@app.route('/terapeutas')
def terapeutas():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_terapeutas")
  Terapeutas = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('terapeutas.html', Terapeutas=Terapeutas)


# Ficha del terapeuta (SP) con sus pacientes activos (vista)
@app.route('/terapeuta/<int:id_terapeuta>')
def terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerterapeuta(%s, NULL)", (id_terapeuta,))
  cur.execute("FETCH ALL FROM cursor_terapeuta")
  Terapeuta = cur.fetchone()

  cur.execute("SELECT * FROM v_pacientes_terapeuta WHERE id_terapeuta = %s", (id_terapeuta,))
  Pacientes = cur.fetchall()

  cur.close()
  conexion.close()

  if Terapeuta is None:
    return no_encontrado()
  return render_template('terapeuta.html', Terapeuta=Terapeuta, Pacientes=Pacientes)


# El formulario necesita la lista de areas para el <select>
@app.route('/insertar_terapeuta')
def insertar_terapeuta():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  return render_template('insertar_terapeuta.html', Areas=obtener_areas(), Datos={}, AreaElegida=None)


@app.route('/registra_terapeuta', methods=['POST'])
def registra_terapeuta():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  errores = validar_terapeuta(request.form)
  if errores:
    mostrar_errores(errores)
    return render_template('insertar_terapeuta.html', Areas=obtener_areas(), Datos=request.form,
                           AreaElegida=int(request.form['id_area']))

  nombres = request.form['nombres'].strip()
  apellidos = request.form['apellidos'].strip()
  cedula = request.form['cedula_profesional'].strip()
  mail = request.form['email'].strip() or None
  tel = request.form['telefono'].strip() or None
  area = request.form['id_area']

  if ejecutar("CALL sp_insertaterapeuta(%s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, cedula, mail, tel, area),
              'Terapeuta registrado.'):
    return redirect(url_for('terapeutas'))
  return render_template('insertar_terapeuta.html', Areas=obtener_areas(), Datos=request.form,
                         AreaElegida=int(area))


@app.route('/editar_terapeuta/<int:id_terapeuta>')
def editar_terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerterapeuta(%s, NULL)", (id_terapeuta,))
  cur.execute("FETCH ALL FROM cursor_terapeuta")
  Terapeuta = cur.fetchone()

  cur.close()
  conexion.close()

  if Terapeuta is None:
    return no_encontrado()
  return render_template('editar_terapeuta.html', Terapeuta=Terapeuta, Areas=obtener_areas())


@app.route('/actualizar_terapeuta', methods=['POST'])
def actualizar_terapeuta():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  id_terapeuta = request.form['id_terapeuta']

  errores = validar_terapeuta(request.form)
  if errores:
    mostrar_errores(errores)
    return redirect(url_for('editar_terapeuta', id_terapeuta=id_terapeuta))

  nombres = request.form['nombres'].strip()
  apellidos = request.form['apellidos'].strip()
  cedula = request.form['cedula_profesional'].strip()
  mail = request.form['email'].strip() or None
  tel = request.form['telefono'].strip() or None
  area = request.form['id_area']

  if ejecutar("CALL sp_actualizaterapeuta(%s, %s, %s, %s, %s, %s, %s)",
              (id_terapeuta, nombres, apellidos, cedula, mail, tel, area),
              'Datos del terapeuta actualizados.'):
    return redirect(url_for('terapeuta', id_terapeuta=id_terapeuta))
  return redirect(url_for('editar_terapeuta', id_terapeuta=id_terapeuta))


@app.route('/baja_terapeuta/<int:id_terapeuta>', methods=['POST'])
def baja_terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  ejecutar("CALL sp_bajaterapeuta(%s)", (id_terapeuta,),
           'Terapeuta dado de baja; su usuario quedó desactivado.')
  return redirect(url_for('terapeuta', id_terapeuta=id_terapeuta))


# =====================================================================
# Sesiones
# =====================================================================
@app.route('/sesiones')
def sesiones():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  # El terapeuta solo ve sus sesiones; los demas pueden filtrar por terapeuta
  if session['rol'] == 'terapeuta':
    terapeuta = session['id_terapeuta']
  else:
    terapeuta = None
    filtro = request.args.get('terapeuta', '')
    if filtro.isdigit():
      terapeuta = int(filtro)
  estado = request.args.get('estado') or None

  conexion = conectar()
  cur = conexion.cursor()

  # Si un filtro viene vacio se manda NULL y el SP no filtra por el
  cur.execute("CALL sp_obtenersesiones(%s, %s, NULL)", (terapeuta, estado))
  cur.execute("FETCH ALL FROM cursor_sesiones")
  Sesiones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('sesiones.html', Sesiones=Sesiones,
                         Terapeutas=obtener_terapeutas_activos(), Estados=obtener_estados_sesion(),
                         FiltroTerapeuta=terapeuta, FiltroEstado=estado)


# El formulario lista los pacientes activos (el mismo SP de la lista de pacientes)
@app.route('/insertar_sesion')
def insertar_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpacientes(NULL, 'activo', NULL)")
  cur.execute("FETCH ALL FROM cursor_pacientes")
  Pacientes = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_sesion.html', Pacientes=Pacientes, Modalidades=obtener_modalidades())


@app.route('/registra_sesion', methods=['POST'])
def registra_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  id_paciente = request.form['id_paciente']
  fecha_hora = request.form['fecha_hora']
  duracion = request.form['duracion_min']
  modalidad = request.form['modalidad']
  motivo = request.form['motivo'].strip() or None

  # El SP revisa que el paciente tenga terapeuta, que la fecha sea futura y que no haya traslape
  if ejecutar("CALL sp_insertasesion(%s, %s, %s, %s, %s)",
              (id_paciente, fecha_hora, duracion, modalidad, motivo), 'Sesión programada.'):
    return redirect(url_for('sesiones'))
  return redirect(url_for('insertar_sesion'))


def obtener_sesion(id_sesion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_obtenersesion(%s, NULL)", (id_sesion,))
  cur.execute("FETCH ALL FROM cursor_sesion")
  Sesion = cur.fetchone()
  cur.close()
  conexion.close()
  return Sesion


# Detalle de una sesion: sus datos, el formulario para editarla y el cambio de estado
@app.route('/sesion/<int:id_sesion>')
def sesion(id_sesion):
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  Sesion = obtener_sesion(id_sesion)
  if Sesion is None:
    return no_encontrado()
  return render_template('sesion.html', Sesion=Sesion, Estados=obtener_estados_sesion(),
                         Modalidades=obtener_modalidades())


@app.route('/actualizar_sesion', methods=['POST'])
def actualizar_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  id_sesion = request.form['id_sesion']
  fecha_hora = request.form['fecha_hora']
  duracion = request.form['duracion_min']
  modalidad = request.form['modalidad']
  motivo = request.form['motivo'].strip() or None

  ejecutar("CALL sp_actualizasesion(%s, %s, %s, %s, %s)",
           (id_sesion, fecha_hora, duracion, modalidad, motivo), 'Sesión actualizada.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


@app.route('/estado_sesion/<int:id_sesion>', methods=['POST'])
def estado_sesion(id_sesion):
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  estado = request.form['estado']

  Sesion = obtener_sesion(id_sesion)
  if Sesion is None:
    return no_encontrado()

  # Un terapeuta solo cambia el estado de sus propias sesiones (Sesion[14] = id del terapeuta)
  if session['rol'] == 'terapeuta' and Sesion[14] != session['id_terapeuta']:
    flash('Solo puedes cambiar el estado de tus propias sesiones.', 'error')
  else:
    ejecutar("CALL sp_cambiaestadosesion(%s, %s)", (id_sesion, estado), 'Estado de la sesión actualizado.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


# =====================================================================
# Consultas: JOINs, agregaciones, subconsultas, CTE y funciones de ventana
# =====================================================================

# Cada consulta es una vista de 05_vistas.sql: (vista, tecnica, titulo, explicacion, columnas)
CONSULTAS = [
  ('v_sesiones_detalle', 'INNER JOIN (5 tablas)', 'Sesiones de esta semana',
   'Une sesiones, asignaciones, pacientes, terapeutas y áreas. Solo salen las filas que tienen pareja en todas las tablas.',
   ['Sesión', 'Fecha', 'Código', 'Paciente', 'Terapeuta', 'Área', 'Número', 'Estado']),
  ('v_pacientes_caso', 'LEFT JOIN', 'Pacientes y su caso activo',
   'Todos los pacientes aparecen; si no tienen caso activo, las columnas del terapeuta quedan vacías.',
   ['Código', 'Paciente', 'Estado', 'Terapeuta', 'Caso desde']),
  ('v_carga_terapeutas', 'RIGHT JOIN', 'Carga de cada terapeuta',
   'La tabla de la derecha (terapeutas) se conserva completa: los que no tienen casos salen con 0.',
   ['Terapeuta', 'Estado', 'Casos activos']),
  ('v_sin_pareja', 'FULL OUTER JOIN', 'Pacientes sin terapeuta y terapeutas sin pacientes',
   'Conserva las filas sin pareja de los dos lados (paciente sin caso o terapeuta sin pacientes) y se queda solo con ellas.',
   ['Paciente sin terapeuta', 'Terapeuta sin pacientes']),
  ('v_sesiones_mes_terapeuta', 'CROSS JOIN', 'Sesiones por terapeuta en cada mes del año',
   'Combina cada terapeuta con cada mes (tabla meses) para que los meses sin sesiones aparezcan con 0.',
   ['Terapeuta', 'Mes', 'Sesiones cerradas']),
  ('v_intervalo_sesiones', 'SELF JOIN', 'Días entre sesiones consecutivas',
   'Une la tabla sesiones consigo misma: la sesión n con la n + 1 del mismo caso.',
   ['Código', 'Paciente', 'Pares de sesiones', 'Promedio de días', 'Máximo de días']),
  ('v_resumen_areas', 'COUNT, SUM, AVG, MIN, MAX', 'Resumen por área',
   'Funciones de agregación agrupadas por área con GROUP BY.',
   ['Área', 'Terapeutas', 'Sesiones cerradas', 'Minutos totales', 'Duración promedio', 'Primera sesión', 'Última sesión']),
  ('v_pacientes_sobre_promedio', 'Subconsulta', 'Pacientes por encima del promedio de sesiones',
   'El HAVING compara contra el promedio que calcula una subconsulta.',
   ['Código', 'Paciente', 'Sesiones cerradas']),
  ('v_terapeutas_sin_sesiones_mes', 'Subconsulta NOT IN', 'Terapeutas sin sesiones este mes',
   'La subconsulta lista a los terapeutas con sesiones cerradas este mes; salen los activos que no están en esa lista.',
   ['Terapeuta', 'Área']),
  ('v_adherencia_terapeuta', 'CTE (WITH)', 'Adherencia por terapeuta',
   'Dos consultas con nombre (programadas y asistidas) que se usan como tablas en la consulta final.',
   ['Terapeuta', 'Programadas', 'Asistidas', 'Adherencia %']),
  ('v_ranking_terapeutas', 'ROW_NUMBER y RANK', 'Ranking de terapeutas (90 días)',
   'ROW_NUMBER numera las filas; RANK repite el lugar cuando dos terapeutas empatan.',
   ['ROW_NUMBER', 'RANK', 'Terapeuta', 'Área', 'Sesiones cerradas']),
]


@app.route('/consultas')
def consultas():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  vista = request.args.get('v', CONSULTAS[0][0])

  # El nombre de la vista se pega en el SQL, asi que solo se aceptan las de la lista
  Consulta = None
  for consulta in CONSULTAS:
    if consulta[0] == vista:
      Consulta = consulta
  if Consulta is None:
    return no_encontrado()

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM " + vista)
  Filas = cur.fetchall()

  cur.close()
  conexion.close()

  # Consulta[4] son los titulos de las columnas de la vista
  return render_template('consultas.html', Consultas=CONSULTAS, Consulta=Consulta, Filas=Filas)
