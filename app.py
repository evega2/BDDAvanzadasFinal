from flask import Flask, request, render_template, redirect, url_for, session, flash
from werkzeug.security import generate_password_hash, check_password_hash
from datetime import date, datetime
import os
import psycopg
from psycopg import errors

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

# Revisa que haya una sesion iniciada, que la cuenta siga activa y, si se dan roles, que el
# usuario tenga uno de ellos. Regresa la redireccion que toca, o None si puede pasar.
# Cada ruta privada empieza con:
#   acceso = revisar_acceso(['administrador', 'recepcion'])     ([] = cualquier usuario)
#   if acceso:
#     return acceso
def revisar_acceso(roles):
  if 'id_usuario' not in session:
    flash('Inicia sesión para continuar.', 'aviso')
    return redirect(url_for('login', siguiente=request.path))
  # Se pregunta a la base en cada pagina: si el administrador desactiva la cuenta,
  # el usuario pierde el acceso aunque ya hubiera iniciado sesion.
  # Es la primera consulta de cada pagina privada: si PostgreSQL no responde, se avisa aqui.
  try:
    activo = usuario_activo(session['id_usuario'])
  except psycopg.OperationalError:
    return sin_conexion()
  if not activo:
    session.clear()
    flash('Tu usuario fue desactivado. Habla con el administrador.', 'error')
    return redirect(url_for('login'))
  if roles and session['rol'] not in roles:
    flash('Tu usuario no tiene acceso a esa sección.', 'error')
    return redirect(url_for('principal'))
  return None


def usuario_activo(id_usuario):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_usuario_activo(%s)", (id_usuario,))
  activo = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return activo


# Un terapeuta solo ve lo suyo: los SP reciben su id. Los demas roles mandan NULL (todo).
def filtro_terapeuta():
  if session.get('rol') == 'terapeuta':
    return session['id_terapeuta']
  return None


def puede_ver_paciente(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_puede_ver_paciente(%s, %s)", (filtro_terapeuta(), id_paciente))
  permitido = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return permitido


# A que paciente pertenece un objetivo, un acuerdo o una sesion. Los permisos se revisan
# con ese paciente y no con el id_paciente del formulario, que se puede cambiar a mano.
def paciente_de_objetivo(id_objetivo):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_paciente_objetivo(%s)", (id_objetivo,))
  id_paciente = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return id_paciente


def paciente_de_acuerdo(id_acuerdo):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_paciente_acuerdo(%s)", (id_acuerdo,))
  id_paciente = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return id_paciente


def paciente_de_sesion(id_sesion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_paciente_sesion(%s)", (id_sesion,))
  id_paciente = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return id_paciente


def paciente_de_asignacion(id_asignacion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_paciente_asignacion(%s)", (id_asignacion,))
  id_paciente = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return id_paciente


def paciente_de_plan(id_plan):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_paciente_plan(%s)", (id_plan,))
  id_paciente = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return id_paciente


# Mensajes para las restricciones UNIQUE de las tablas
MENSAJES_UNICOS = {
  'uq_terapeutas_cedula': 'Ya hay un terapeuta con esa cédula profesional.',
  'uq_terapeutas_email': 'Ya hay un terapeuta con ese email.',
  'uq_usuarios_usuario': 'Ese nombre de usuario ya existe.',
  'uq_asignacion_activa': 'El paciente ya tiene un caso activo.',
  'uq_plan_vigente': 'Este caso ya tiene un plan vigente.',
}


# Ejecuta un CALL que modifica datos dentro de una transaccion.
# Si todo sale bien hace commit; si el SP lanza un RAISE EXCEPTION o se viola una
# restriccion, hace rollback (no queda nada a medias) y muestra el error con flash.
def ejecutar(sql, parametros, mensaje_exito):
  try:
    conexion = conectar()
  except psycopg.OperationalError:
    flash('No hay conexión con la base de datos; no se guardó nada.', 'error')
    return False
  cur = conexion.cursor()
  try:
    cur.execute(sql, parametros)
    conexion.commit()
    flash(mensaje_exito, 'exito')
    return True
  except errors.RaiseException as e:
    conexion.rollback()
    flash(e.diag.message_primary, 'error')
  except errors.UniqueViolation as e:
    conexion.rollback()
    flash(MENSAJES_UNICOS.get(e.diag.constraint_name, 'Ya existe un registro con esos datos.'), 'error')
  except errors.CheckViolation as e:
    conexion.rollback()
    flash('Algún dato está fuera del rango permitido (' + str(e.diag.constraint_name) + ').', 'error')
  except psycopg.Error as e:
    conexion.rollback()
    flash('No se pudo guardar: ' + str(e.diag.message_primary), 'error')
  finally:
    cur.close()
    conexion.close()
  return False


# Pagina de error cuando PostgreSQL no responde (en lugar del error de Python)
def sin_conexion():
  return render_template('error.html', Titulo='Sin conexión con la base de datos',
                         Mensaje='Revisa que PostgreSQL esté encendido y que las variables DB_* sean correctas.'), 503


# Pagina de error cuando el registro que se pide no existe
def no_encontrado():
  return render_template('error.html', Titulo='Página no encontrada',
                         Mensaje='La dirección no existe o el registro fue eliminado.'), 404


@app.route('/login', methods=['GET', 'POST'])
def login():
  # pagina a la que se queria entrar antes de iniciar sesion
  siguiente = request.args.get('siguiente', '')

  if request.method == 'GET':
    return render_template('login.html', Usuario='', Siguiente=siguiente)

  usuario = request.form['usuario'].strip()
  contrasena = request.form['contrasena']

  try:
    conexion = conectar()
  except psycopg.OperationalError:
    return sin_conexion()
  cur = conexion.cursor()
  cur.execute("CALL sp_login(%s, NULL)", (usuario,))
  cur.execute("FETCH ALL FROM cursor_login")
  Datos = cur.fetchone()

  # Datos: [0] id, [1] hash, [2] rol, [3] id_terapeuta, [4] activo
  valido = False
  if Datos and Datos[4]:
    try:
      valido = check_password_hash(Datos[1], contrasena)
    except ValueError:
      # el hash '!' de los datos de prueba no es valido: nadie entra hasta fijar una contraseña
      valido = False

  if not valido:
    cur.close()
    conexion.close()
    flash('Usuario o contraseña incorrectos, o el usuario está desactivado.', 'error')
    return render_template('login.html', Usuario=usuario, Siguiente=siguiente)

  session.clear()
  session['id_usuario'] = Datos[0]
  session['usuario'] = usuario
  session['rol'] = Datos[2]
  session['id_terapeuta'] = Datos[3]

  cur.execute("CALL sp_registraacceso(%s, 'LOGIN')", (Datos[0],))
  conexion.commit()
  cur.close()
  conexion.close()

  # solo se regresa a una pagina de la misma aplicacion ('/...' pero no '//otro-sitio')
  if siguiente.startswith('/') and not siguiente.startswith('//'):
    return redirect(siguiente)
  return redirect(url_for('principal'))


@app.route('/logout', methods=['POST'])
def logout():
  if 'id_usuario' in session:
    conexion = conectar()
    cur = conexion.cursor()
    cur.execute("CALL sp_registraacceso(%s, 'LOGOUT')", (session['id_usuario'],))
    conexion.commit()
    cur.close()
    conexion.close()
  session.clear()
  flash('Sesión cerrada.', 'exito')
  return redirect(url_for('login'))


@app.route('/contrasena', methods=['GET', 'POST'])
def contrasena():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  if request.method == 'GET':
    return render_template('contrasena.html')

  actual = request.form['actual']
  nueva = request.form['nueva']
  confirmacion = request.form['confirmacion']

  if len(nueva) < 8:
    flash('La nueva contraseña debe tener al menos 8 caracteres.', 'error')
    return redirect(url_for('contrasena'))
  if nueva != confirmacion:
    flash('La confirmación no coincide con la nueva contraseña.', 'error')
    return redirect(url_for('contrasena'))

  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_login(%s, NULL)", (session['usuario'],))
  cur.execute("FETCH ALL FROM cursor_login")
  Datos = cur.fetchone()
  cur.close()
  conexion.close()

  if not check_password_hash(Datos[1], actual):
    flash('La contraseña actual no es correcta.', 'error')
    return redirect(url_for('contrasena'))

  ejecutar("CALL sp_cambiacontrasena(%s, %s)", (session['usuario'], generate_password_hash(nueva)),
           'Contraseña actualizada.')
  return redirect(url_for('principal'))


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


def validar_contacto(errores, email, telefono, tel_emergencia=None):
  if email and not email_valido(email):
    errores.append('El email no tiene un formato válido.')
  if telefono and not telefono_valido(telefono):
    errores.append('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).')
  if tel_emergencia and not telefono_valido(tel_emergencia):
    errores.append('El teléfono de emergencia no tiene un formato válido.')


def validar_paciente(formulario):
  errores = []
  if not formulario['nombres'].strip() or not formulario['apellidos'].strip():
    errores.append('Nombres y apellidos son obligatorios.')
  try:
    nacimiento = date.fromisoformat(formulario['fecha_nacimiento'])
    if nacimiento > date.today():
      errores.append('La fecha de nacimiento no puede ser futura.')
    elif nacimiento.year < date.today().year - 120:
      errores.append('Revisa la fecha de nacimiento.')
  except ValueError:
    errores.append('La fecha de nacimiento no es válida.')
  validar_contacto(errores, formulario['email'], formulario['telefono'], formulario['telefono_emergencia'])
  return errores


def mostrar_errores(errores):
  for error in errores:
    flash(error, 'error')


# =====================================================================
# Inicio: indicadores, proximas sesiones y pendientes
# =====================================================================
@app.route('/')
def principal():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  # El auditor no trabaja con pacientes: su pagina de entrada son las consultas
  if session['rol'] == 'auditor':
    return redirect(url_for('consultas'))

  terapeuta = filtro_terapeuta()
  # Recepcion no ve informacion clinica: ni acuerdos ni objetivos de los pacientes
  clinico = session['rol'] != 'recepcion'
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_resumeninicio(%s, %s, NULL)", (terapeuta, clinico))
  cur.execute("FETCH ALL FROM cursor_inicio")
  Resumen = cur.fetchone()

  # Las primeras 8 sesiones por atender de los proximos 7 dias.
  # id_terapeuta = COALESCE(%s, id_terapeuta): con NULL (todos) la condicion siempre es verdadera
  cur.execute("""SELECT id_sesion, hora, codigo_paciente, paciente, terapeuta, modalidad, estado,
                        id_paciente, es_hoy, dia_corto, estado_texto
                 FROM v_agenda
                 WHERE esta_semana AND por_atender AND id_terapeuta = COALESCE(%s, id_terapeuta)
                 LIMIT 8""", (terapeuta,))
  Proximas = cur.fetchall()

  # Una vista por cada tipo de pendiente
  cur.execute("SELECT * FROM v_pend_sesiones WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
  PendSesiones = cur.fetchall()

  cur.execute("SELECT * FROM v_pend_sinsesion WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
  PendSinSesion = cur.fetchall()

  PendAcuerdos = []
  if clinico:
    cur.execute("SELECT * FROM v_pend_acuerdos WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
    PendAcuerdos = cur.fetchall()

  cur.execute("SELECT * FROM v_pend_sinplan WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
  PendSinPlan = cur.fetchall()

  cur.execute("SELECT * FROM v_pend_planes WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
  PendPlanes = cur.fetchall()

  PendObjetivos = []
  if clinico:
    cur.execute("SELECT * FROM v_pend_objetivos WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
    PendObjetivos = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('index.html', Resumen=Resumen, Proximas=Proximas,
                         PendSesiones=PendSesiones, PendSinSesion=PendSinSesion,
                         PendAcuerdos=PendAcuerdos, PendSinPlan=PendSinPlan,
                         PendPlanes=PendPlanes, PendObjetivos=PendObjetivos)


# =====================================================================
# Pacientes
# =====================================================================

# Lista de pacientes con busqueda por nombre o codigo y filtro por estado
@app.route('/pacientes')
def pacientes():
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  busqueda = request.args.get('q', '').strip()
  estado = request.args.get('estado', '')

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpacientes(%s, %s, %s, NULL)",
              (filtro_terapeuta(), busqueda or None, estado or None))
  cur.execute("FETCH ALL FROM cursor_pacientes")
  Pacientes = cur.fetchall()

  # Total sin filtros: todos los pacientes, o los casos activos del terapeuta
  if filtro_terapeuta() is None:
    cur.execute("SELECT COUNT(*) FROM pacientes")
  else:
    cur.execute("SELECT COUNT(*) FROM v_casos WHERE estado = 'activa' AND id_terapeuta = %s", (filtro_terapeuta(),))
  Total = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('registros.html', Pacientes=Pacientes, Total=Total,
                         Busqueda=busqueda, Estado=estado)


# Formulario para registrar un paciente
@app.route('/insertar')
def insertar():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  return render_template('insertar.html', Datos={})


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
  if errores:
    mostrar_errores(errores)
    return render_template('insertar.html', Datos=request.form)

  nombres = request.form['nombres'].strip()
  apellidos = request.form['apellidos'].strip()
  fecha_n = request.form['fecha_nacimiento']
  genero = request.form['genero'] or None
  mail = request.form['email'].strip() or None
  tel = request.form['telefono'].strip() or None
  dir = request.form['direccion'].strip() or None
  contacto = request.form['contacto_emergencia'].strip() or None
  tel_emerg = request.form['telefono_emergencia'].strip() or None
  # el checkbox manda 'true' si se marcó; si no, llega el campo oculto con 'false'
  anonimo = request.form['acepta_anonimo']

  if ejecutar("CALL sp_insertapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, tratamiento, anonimo),
              'Paciente registrado.'):
    return redirect(url_for('pacientes'))
  # si el SP rechazo el registro (por ejemplo, un duplicado) se regresa al formulario con los datos
  return render_template('insertar.html', Datos=request.form)


# Carga un paciente en el formulario de edicion
@app.route('/editar/<int:id_paciente>', methods=['GET'])
def editar(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("""SELECT id_paciente, nombres, apellidos, fecha_nacimiento, genero, email, telefono,
                        direccion, contacto_emergencia, telefono_emergencia, estado, codigo_paciente
                 FROM pacientes WHERE id_paciente = %s""", (id_paciente,))
  Paciente = cur.fetchone()

  cur.close()
  conexion.close()

  if Paciente is None:
    return no_encontrado()
  return render_template('actualizar.html', Paciente=Paciente)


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
  estado = request.form['estado']

  if ejecutar("CALL sp_actualizapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (id_paciente, nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, estado),
              'Datos del paciente actualizados.'):
    return redirect(url_for('expediente', id_paciente=id_paciente))
  return redirect(url_for('editar', id_paciente=id_paciente))


# Baja logica: el paciente queda inactivo y su expediente se conserva
@app.route('/baja_paciente/<int:id_paciente>', methods=['POST'])
def baja_paciente(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  ejecutar("CALL sp_cambiaestadopaciente(%s, 'inactivo')", (id_paciente,), 'Paciente dado de baja.')
  return redirect(url_for('pacientes'))


@app.route('/reactivar_paciente/<int:id_paciente>', methods=['POST'])
def reactivar_paciente(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  ejecutar("CALL sp_cambiaestadopaciente(%s, 'activo')", (id_paciente,), 'Paciente reactivado.')
  return redirect(url_for('pacientes'))


# Expediente: resumen, objetivos del plan vigente, acuerdos e historial de sesiones.
# Son varios SP en la misma conexion; cada uno abre su propio cursor.
@app.route('/expediente/<int:id_paciente>')
def expediente(id_paciente):
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  if not puede_ver_paciente(id_paciente):
    flash('Ese paciente no está en tus casos activos.', 'error')
    return redirect(url_for('pacientes'))

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_resumen_paciente WHERE id_paciente = %s", (id_paciente,))
  Resumen = cur.fetchone()

  if Resumen is None:
    cur.close()
    conexion.close()
    return no_encontrado()

  cur.execute("SELECT * FROM v_objetivos_paciente WHERE id_paciente = %s", (id_paciente,))
  Objetivos = cur.fetchall()

  # todas las sesiones, de la mas reciente a la mas antigua:
  # las primeras 10 se muestran y el resto queda en "sesiones anteriores"
  cur.execute("SELECT * FROM v_sesiones_paciente WHERE id_paciente = %s", (id_paciente,))
  Todas = cur.fetchall()
  Sesiones = Todas[:10]
  Anteriores = Todas[10:]

  # sesiones cerradas para el formulario de acuerdos
  cur.execute("""SELECT id_sesion, numero_sesion, dia FROM v_sesiones_paciente
                 WHERE id_paciente = %s AND estado = 'cerrada'""", (id_paciente,))
  Cerradas = cur.fetchall()

  cur.execute("SELECT * FROM v_acuerdos_paciente WHERE id_paciente = %s", (id_paciente,))
  Acuerdos = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('expediente.html', Resumen=Resumen, Objetivos=Objetivos,
                         Sesiones=Sesiones, Anteriores=Anteriores,
                         Cerradas=Cerradas, Acuerdos=Acuerdos)


# Registra una nueva medicion de un objetivo desde el expediente
@app.route('/avance_objetivo/<int:id_objetivo>', methods=['POST'])
def avance_objetivo(id_objetivo):
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  valor = request.form['valor_actual']

  id_paciente = paciente_de_objetivo(id_objetivo)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Ese objetivo no es de tus pacientes.', 'error')
    return redirect(url_for('pacientes'))

  ejecutar("CALL sp_actualizaobjetivo(%s, %s)", (id_objetivo, valor), 'Medición registrada.')
  return redirect(url_for('expediente', id_paciente=id_paciente))


# Agrega un acuerdo (tarea) a una sesion cerrada del paciente
@app.route('/registra_acuerdo', methods=['POST'])
def registra_acuerdo():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = request.form['id_sesion']
  descripcion = request.form['descripcion'].strip()
  fecha_limite = request.form['fecha_limite'] or None

  id_paciente = paciente_de_sesion(id_sesion)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Esa sesión no es de tus pacientes.', 'error')
    return redirect(url_for('pacientes'))

  if not descripcion:
    flash('Escribe el acuerdo.', 'error')
  else:
    ejecutar("CALL sp_insertaacuerdo(%s, %s, %s)", (id_sesion, descripcion, fecha_limite), 'Acuerdo agregado.')
  return redirect(url_for('expediente', id_paciente=id_paciente))


# Marca un acuerdo como cumplido o cancelado
@app.route('/estado_acuerdo/<int:id_acuerdo>', methods=['POST'])
def estado_acuerdo(id_acuerdo):
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  estado = request.form['estado']

  id_paciente = paciente_de_acuerdo(id_acuerdo)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Ese acuerdo no es de tus pacientes.', 'error')
    return redirect(url_for('pacientes'))

  ejecutar("CALL sp_actualizaacuerdo(%s, %s)", (id_acuerdo, estado), 'Acuerdo actualizado.')
  return redirect(url_for('expediente', id_paciente=id_paciente))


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
  Total = (len(Terapeutas),)

  cur.close()
  conexion.close()

  return render_template('terapeutas.html', Terapeutas=Terapeutas, Total=Total)


# Ficha del terapeuta con sus casos activos
@app.route('/terapeuta/<int:id_terapeuta>')
def terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_terapeuta_ficha WHERE id_terapeuta = %s", (id_terapeuta,))
  Terapeuta = cur.fetchone()

  cur.execute("SELECT * FROM v_casos_terapeuta WHERE id_terapeuta = %s", (id_terapeuta,))
  Casos = cur.fetchall()

  cur.close()
  conexion.close()

  if Terapeuta is None:
    return no_encontrado()
  return render_template('terapeuta.html', Terapeuta=Terapeuta, Casos=Casos)


def obtener_areas():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT id_area, nombre FROM areas ORDER BY nombre")
  Areas = cur.fetchall()
  cur.close()
  conexion.close()
  return Areas


def validar_terapeuta(formulario):
  errores = []
  if not formulario['nombres'].strip() or not formulario['apellidos'].strip():
    errores.append('Nombres y apellidos son obligatorios.')
  if not formulario['cedula_profesional'].strip():
    errores.append('La cédula profesional es obligatoria.')
  validar_contacto(errores, formulario['email'], formulario['telefono'])
  return errores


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

  # La cuenta de acceso es opcional: si se escribe un usuario, la contraseña es obligatoria
  usuario = request.form['usuario'].strip() or None
  hash = None
  if usuario:
    if len(request.form['contrasena']) < 8:
      errores.append('La contraseña del usuario debe tener al menos 8 caracteres.')
    else:
      hash = generate_password_hash(request.form['contrasena'])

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

  if ejecutar("CALL sp_insertaterapeuta(%s, %s, %s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, cedula, mail, tel, area, usuario, hash),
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

  cur.execute("SELECT * FROM v_terapeuta_ficha WHERE id_terapeuta = %s", (id_terapeuta,))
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

  if ejecutar("CALL sp_actualizaterapeuta(%s, %s, %s, %s, %s, %s, %s)",
              (id_terapeuta, request.form['nombres'].strip(), request.form['apellidos'].strip(),
               request.form['cedula_profesional'].strip(), request.form['email'].strip() or None,
               request.form['telefono'].strip() or None, request.form['id_area']),
              'Datos del terapeuta actualizados.'):
    return redirect(url_for('terapeuta', id_terapeuta=id_terapeuta))
  return redirect(url_for('editar_terapeuta', id_terapeuta=id_terapeuta))


@app.route('/baja_terapeuta/<int:id_terapeuta>', methods=['POST'])
def baja_terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  ejecutar("CALL sp_cambiaestadoterapeuta(%s, 'inactivo')", (id_terapeuta,),
           'Terapeuta dado de baja; su usuario quedó desactivado.')
  return redirect(url_for('terapeuta', id_terapeuta=id_terapeuta))


@app.route('/reactivar_terapeuta/<int:id_terapeuta>', methods=['POST'])
def reactivar_terapeuta(id_terapeuta):
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  ejecutar("CALL sp_cambiaestadoterapeuta(%s, 'activo')", (id_terapeuta,), 'Terapeuta reactivado.')
  return redirect(url_for('terapeuta', id_terapeuta=id_terapeuta))


# =====================================================================
# Casos (asignaciones terapeuta-paciente)
# =====================================================================
@app.route('/asignaciones')
def asignaciones():
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  terapeuta = filtro_terapeuta()
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("""SELECT * FROM v_casos
                 WHERE estado = 'activa' AND id_terapeuta = COALESCE(%s, id_terapeuta)""", (terapeuta,))
  Activos = cur.fetchall()

  cur.execute("""SELECT * FROM v_casos
                 WHERE estado <> 'activa' AND id_terapeuta = COALESCE(%s, id_terapeuta)""", (terapeuta,))
  Cerrados = cur.fetchall()

  Total = (len(Activos), len(Cerrados))

  cur.close()
  conexion.close()

  return render_template('asignaciones.html', Activos=Activos, Cerrados=Cerrados, Total=Total)


# El formulario necesita dos listas: pacientes sin asignacion y terapeutas activos
@app.route('/insertar_asignacion')
def insertar_asignacion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_pacientes_sin_caso")
  Pacientes = cur.fetchall()

  cur.execute("""SELECT id_terapeuta, nombre_completo, area FROM v_terapeutas
                 WHERE estado = 'activo' ORDER BY apellidos""")
  Terapeutas = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_asignacion.html', Pacientes=Pacientes, Terapeutas=Terapeutas)


@app.route('/registra_asignacion', methods=['POST'])
def registra_asignacion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  id_paciente = request.form['id_paciente']
  id_terapeuta = request.form['id_terapeuta']
  motivo = request.form['motivo'].strip() or None

  if ejecutar("CALL sp_insertaasignacion(%s, %s, %s)", (id_paciente, id_terapeuta, motivo), 'Caso abierto.'):
    return redirect(url_for('asignaciones'))
  return redirect(url_for('insertar_asignacion'))


@app.route('/finalizar_asignacion/<int:id_asignacion>', methods=['POST'])
def finalizar_asignacion(id_asignacion):
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  ejecutar("CALL sp_finalizaasignacion(%s, %s)", (id_asignacion, session['id_usuario']),
           'Caso cerrado: se cerró su plan y se cancelaron sus sesiones futuras.')
  return redirect(url_for('asignaciones'))


# =====================================================================
# Planes terapeuticos y objetivos
# =====================================================================
@app.route('/planes')
def planes():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  terapeuta = filtro_terapeuta()
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_planes WHERE id_terapeuta = COALESCE(%s, id_terapeuta)", (terapeuta,))
  Planes = cur.fetchall()

  # cuantos planes estan vigentes (columna 8 = estado)
  vigentes = 0
  for plan in Planes:
    if plan[8] == 'vigente':
      vigentes = vigentes + 1
  Total = (vigentes,)

  cur.close()
  conexion.close()

  return render_template('planes.html', Planes=Planes, Total=Total)


@app.route('/insertar_plan')
def insertar_plan():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  # casos activos que todavia no tienen plan vigente
  cur.execute("""SELECT id_asignacion, codigo_paciente, paciente, terapeuta FROM v_casos
                 WHERE estado = 'activa' AND NOT tiene_plan AND id_terapeuta = COALESCE(%s, id_terapeuta)
                 ORDER BY codigo_paciente""", (filtro_terapeuta(),))
  Asignaciones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_plan.html', Asignaciones=Asignaciones)


@app.route('/registra_plan', methods=['POST'])
def registra_plan():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_asignacion = request.form['id_asignacion']
  objetivo_general = request.form['objetivo_general'].strip()
  enfoque = request.form['enfoque'].strip() or None
  fecha_revision = request.form['fecha_revision']

  id_paciente = paciente_de_asignacion(id_asignacion)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Ese caso no es de tus pacientes.', 'error')
    return redirect(url_for('planes'))

  if not objetivo_general:
    flash('Escribe el objetivo general.', 'error')
    return redirect(url_for('insertar_plan'))

  if ejecutar("CALL sp_insertaplan(%s, %s, %s, %s)",
              (id_asignacion, objetivo_general, enfoque, fecha_revision), 'Plan creado.'):
    return redirect(url_for('planes'))
  return redirect(url_for('insertar_plan'))


@app.route('/insertar_objetivo')
def insertar_objetivo():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("""SELECT id_plan, codigo_paciente, paciente, objetivo_general FROM v_planes
                 WHERE estado = 'vigente' AND id_terapeuta = COALESCE(%s, id_terapeuta)
                 ORDER BY codigo_paciente""", (filtro_terapeuta(),))
  Planes = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_objetivo.html', Planes=Planes)


@app.route('/registra_objetivo', methods=['POST'])
def registra_objetivo():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_plan = request.form['id_plan']
  descripcion = request.form['descripcion'].strip()
  indicador = request.form['indicador'].strip()
  inicial = request.form['valor_inicial']
  meta = request.form['valor_meta']
  fecha_obj = request.form['fecha_objetivo'] or None

  id_paciente = paciente_de_plan(id_plan)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Ese plan no es de tus pacientes.', 'error')
    return redirect(url_for('planes'))

  if not descripcion or not indicador:
    flash('Descripción e indicador son obligatorios.', 'error')
    return redirect(url_for('insertar_objetivo'))

  if ejecutar("CALL sp_insertaobjetivo(%s, %s, %s, %s, %s, %s)",
              (id_plan, descripcion, indicador, inicial, meta, fecha_obj), 'Objetivo agregado.'):
    return redirect(url_for('planes'))
  return redirect(url_for('insertar_objetivo'))


# =====================================================================
# Agenda y sesiones
# =====================================================================
@app.route('/sesiones')
def sesiones():
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  # El terapeuta solo ve su agenda; los demas pueden filtrar por terapeuta y por estado
  terapeuta = filtro_terapeuta()
  filtro = request.args.get('terapeuta', '')
  if terapeuta is None and filtro.isdigit():
    terapeuta = int(filtro)
  estado = request.args.get('estado') or None

  conexion = conectar()
  cur = conexion.cursor()

  # Proximas: los dias y las sesiones de hoy en adelante.
  # COALESCE(%s, columna): si el filtro viene vacio (NULL), no filtra.
  cur.execute("""SELECT DISTINCT fecha, es_hoy, dia, fecha_texto FROM v_agenda
                 WHERE periodo = 'proxima'
                   AND id_terapeuta = COALESCE(%s, id_terapeuta) AND estado = COALESCE(%s, estado)
                 ORDER BY fecha""", (terapeuta, estado))
  DiasProximos = cur.fetchall()

  cur.execute("""SELECT id_sesion, hora, codigo_paciente, paciente, terapeuta, numero_sesion, modalidad,
                        estado, id_paciente, fecha, estado_texto, ya_empezo
                 FROM v_agenda
                 WHERE periodo = 'proxima'
                   AND id_terapeuta = COALESCE(%s, id_terapeuta) AND estado = COALESCE(%s, estado)""",
              (terapeuta, estado))
  Proximas = cur.fetchall()
  Total = (len(Proximas),)

  # Ultimos 14 dias (los dias del mas reciente al mas antiguo)
  cur.execute("""SELECT DISTINCT fecha, dia, fecha_texto FROM v_agenda
                 WHERE periodo = 'pasada'
                   AND id_terapeuta = COALESCE(%s, id_terapeuta) AND estado = COALESCE(%s, estado)
                 ORDER BY fecha DESC""", (terapeuta, estado))
  DiasPasados = cur.fetchall()

  cur.execute("""SELECT id_sesion, hora, codigo_paciente, paciente, terapeuta, numero_sesion, modalidad,
                        estado, id_paciente, fecha, estado_texto, por_atender
                 FROM v_agenda
                 WHERE periodo = 'pasada'
                   AND id_terapeuta = COALESCE(%s, id_terapeuta) AND estado = COALESCE(%s, estado)""",
              (terapeuta, estado))
  Pasadas = cur.fetchall()

  # listas para los filtros
  cur.execute("""SELECT id_terapeuta, nombre_completo, area FROM v_terapeutas
                 WHERE estado = 'activo' ORDER BY apellidos""")
  Terapeutas = cur.fetchall()

  cur.execute("SELECT valor, texto FROM estados_sesion ORDER BY texto")
  Estados = cur.fetchall()

  cur.close()
  conexion.close()

  # al cambiar el estado de una sesion se regresa a esta misma pagina, con los mismos filtros
  return render_template('sesiones.html', DiasProximos=DiasProximos, Proximas=Proximas, Total=Total,
                         DiasPasados=DiasPasados, Pasadas=Pasadas,
                         Terapeutas=Terapeutas, Estados=Estados,
                         FiltroTerapeuta=terapeuta, FiltroEstado=estado,
                         Regreso=request.full_path)


def obtener_modalidades():
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT valor, texto FROM modalidades ORDER BY texto")
  Modalidades = cur.fetchall()
  cur.close()
  conexion.close()
  return Modalidades


@app.route('/insertar_sesion')
def insertar_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("""SELECT id_asignacion, codigo_paciente, paciente, terapeuta FROM v_casos
                 WHERE estado = 'activa' AND id_terapeuta = COALESCE(%s, id_terapeuta)
                 ORDER BY codigo_paciente""", (filtro_terapeuta(),))
  Asignaciones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_sesion.html', Asignaciones=Asignaciones, Modalidades=obtener_modalidades())


@app.route('/registra_sesion', methods=['POST'])
def registra_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  id_asignacion = request.form['id_asignacion']
  fecha_hora = request.form['fecha_hora']
  duracion = request.form['duracion_min']
  modalidad = request.form['modalidad']
  motivo = request.form['motivo'].strip() or None

  id_paciente = paciente_de_asignacion(id_asignacion)
  if id_paciente is None or not puede_ver_paciente(id_paciente):
    flash('Ese caso no es de tus pacientes.', 'error')
    return redirect(url_for('sesiones'))

  try:
    if datetime.fromisoformat(fecha_hora) < datetime.now():
      flash('No se puede programar una sesión en el pasado.', 'error')
      return redirect(url_for('insertar_sesion'))
  except ValueError:
    flash('La fecha y hora no son válidas.', 'error')
    return redirect(url_for('insertar_sesion'))

  if ejecutar("CALL sp_insertasesion(%s, %s, %s, %s, %s)",
              (id_asignacion, fecha_hora, duracion, modalidad, motivo), 'Sesión programada.'):
    return redirect(url_for('sesiones'))
  return redirect(url_for('insertar_sesion'))


def obtener_sesion(id_sesion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT * FROM v_sesion WHERE id_sesion = %s", (id_sesion,))
  Sesion = cur.fetchone()
  cur.close()
  conexion.close()
  return Sesion


# Un terapeuta solo puede tocar las sesiones de sus propios casos
def sesion_permitida(Sesion):
  return session['rol'] != 'terapeuta' or Sesion[17] == session['id_terapeuta']


@app.route('/estado_sesion/<int:id_sesion>', methods=['POST'])
def estado_sesion(id_sesion):
  acceso = revisar_acceso(['administrador', 'recepcion', 'terapeuta'])
  if acceso:
    return acceso
  estado = request.form['estado']
  # solo se regresa a una pagina de la misma aplicacion ('/...' pero no '//otro-sitio')
  regreso = request.form.get('regreso', url_for('sesiones'))
  if not regreso.startswith('/') or regreso.startswith('//'):
    regreso = url_for('sesiones')

  Sesion = obtener_sesion(id_sesion)
  if Sesion is None or not sesion_permitida(Sesion):
    flash('No puedes modificar esa sesión.', 'error')
  elif session['rol'] == 'recepcion' and estado in ('en_curso', 'cerrada'):
    # cerrar una sesion es registrar que se dio la terapia: lo hace el terapeuta
    flash('Recepción puede confirmar, cancelar o marcar inasistencia; cerrar la sesión le toca al terapeuta.', 'error')
  else:
    ejecutar("CALL sp_actualizaestadosesion(%s, %s, %s)", (id_sesion, estado, session['id_usuario']),
             'Estado de la sesión actualizado.')

  return redirect(regreso)


# =====================================================================
# Detalle de sesion: datos, actividades e historial de estados
# =====================================================================
@app.route('/sesion/<int:id_sesion>')
def sesion(id_sesion):
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  Sesion = obtener_sesion(id_sesion)
  if Sesion is None:
    return no_encontrado()
  if not sesion_permitida(Sesion):
    flash('Esa sesión no es de tus casos.', 'error')
    return redirect(url_for('sesiones'))

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_actividades_sesion WHERE id_sesion = %s", (id_sesion,))
  Actividades = cur.fetchall()

  # objetivos del plan del paciente, para ligarles una actividad
  # (Sesion[18] es el caso al que pertenece la sesion)
  cur.execute("SELECT id_objetivo, descripcion FROM v_objetivos_paciente WHERE id_asignacion = %s",
              (Sesion[18],))
  Objetivos = cur.fetchall()

  cur.execute("SELECT * FROM v_historial_sesion WHERE id_sesion = %s", (id_sesion,))
  Historial = cur.fetchall()

  cur.execute("SELECT valor, texto FROM estados_sesion ORDER BY texto")
  Estados = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('sesion.html', Sesion=Sesion, Actividades=Actividades, Objetivos=Objetivos,
                         Historial=Historial, Estados=Estados, Modalidades=obtener_modalidades())


@app.route('/actualizar_sesion', methods=['POST'])
def actualizar_sesion():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = int(request.form['id_sesion'])
  Sesion = obtener_sesion(id_sesion)
  if Sesion is None or not sesion_permitida(Sesion):
    flash('No puedes modificar esa sesión.', 'error')
    return redirect(url_for('sesiones'))

  ejecutar("CALL sp_actualizasesion(%s, %s, %s, %s, %s, %s, %s)",
           (id_sesion, request.form['fecha_hora'], request.form['duracion_min'],
            request.form['modalidad'], request.form['motivo'].strip() or None,
            request.form['observaciones'].strip() or None,
            request.form['proxima_accion'].strip() or None),
           'Sesión actualizada.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


@app.route('/registra_actividad', methods=['POST'])
def registra_actividad():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = int(request.form['id_sesion'])
  Sesion = obtener_sesion(id_sesion)
  if Sesion is None or not sesion_permitida(Sesion):
    flash('No puedes modificar esa sesión.', 'error')
    return redirect(url_for('sesiones'))

  descripcion = request.form['descripcion'].strip()
  id_objetivo = request.form['id_objetivo'] or None

  if not descripcion:
    flash('Describe la actividad.', 'error')
  else:
    ejecutar("CALL sp_insertaactividad(%s, %s, %s)", (id_sesion, id_objetivo, descripcion),
             'Actividad registrada.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


# =====================================================================
# Administracion: usuarios, bitacora y consultas
# =====================================================================
@app.route('/usuarios')
def usuarios():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_usuarios")
  Usuarios = cur.fetchall()
  Total = (len(Usuarios),)

  cur.close()
  conexion.close()

  return render_template('usuarios.html', Usuarios=Usuarios, Total=Total)


@app.route('/estado_usuario/<int:id_usuario>', methods=['POST'])
def estado_usuario(id_usuario):
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  activo = request.form['activo'] == 'true'
  if id_usuario == session['id_usuario'] and not activo:
    flash('No puedes desactivar tu propio usuario.', 'error')
  else:
    ejecutar("CALL sp_cambiaestadousuario(%s, %s)", (id_usuario, activo), 'Usuario actualizado.')
  return redirect(url_for('usuarios'))


@app.route('/restablecer_contrasena', methods=['POST'])
def restablecer_contrasena():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  usuario = request.form['usuario']
  nueva = request.form['nueva']
  if len(nueva) < 8:
    flash('La contraseña debe tener al menos 8 caracteres.', 'error')
  else:
    ejecutar("CALL sp_cambiacontrasena(%s, %s)", (usuario, generate_password_hash(nueva)),
             'Contraseña de ' + usuario + ' restablecida.')
  return redirect(url_for('usuarios'))


@app.route('/bitacora')
def bitacora():
  acceso = revisar_acceso(['administrador', 'auditor'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_bitacora LIMIT 200")
  Registros = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('bitacora.html', Registros=Registros)


# Cada consulta es una vista de 05_vistas.sql: (vista, tecnica, titulo, explicacion, columnas)
CONSULTAS = [
  ('v_sesiones_detalle', 'INNER JOIN', 'Sesiones de esta semana',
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
  ('v_resumen_areas', 'Agregaciones', 'Resumen por área',
   'COUNT, SUM, AVG, MIN y MAX agrupados por área con GROUP BY.',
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
  ('v_ranking_terapeutas', 'ROW_NUMBER, RANK, DENSE_RANK, SUM OVER', 'Ranking de terapeutas (90 días)',
   'Fíjate en los empates: RANK salta posiciones y DENSE_RANK no.',
   ['ROW_NUMBER', 'RANK', 'DENSE_RANK', 'Terapeuta', 'Área', 'Sesiones', 'Total (SUM OVER)']),
  ('v_evolucion_objetivos', 'LAG, LEAD, AVG OVER', 'Evolución de cada objetivo',
   'Cada medición junto a la anterior y la siguiente del mismo objetivo, con el promedio acumulado.',
   ['Objetivo', 'Descripción', 'Fecha', 'Valor', 'Anterior (LAG)', 'Siguiente (LEAD)', 'Promedio acumulado (AVG OVER)']),
  ('v_ultima_sesion_paciente', 'Vista', 'Última sesión de cada paciente',
   'Paciente con la fecha de su última sesión cerrada y los días que han pasado.',
   ['Código', 'Paciente', 'Última sesión', 'Días sin sesión']),
]


@app.route('/consultas')
def consultas():
  acceso = revisar_acceso(['administrador', 'auditor'])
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
  return render_template('consultas.html', Consultas=CONSULTAS, Consulta=Consulta,
                         Filas=Filas, Total=len(Filas))
