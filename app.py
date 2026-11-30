from flask import Flask, request, render_template, redirect, url_for, session, flash, Response
from werkzeug.security import check_password_hash
from datetime import date, datetime
import os
import csv
import io
import psycopg
from pymongo import MongoClient
from pymongo.errors import PyMongoError

app = Flask(__name__)

# configuracion: todo sale de variables de entorno (ver alma.env.ejemplo).
# DB_PASSWORD y SECRET_KEY no tienen valor por defecto: si faltan, la app no arranca.
DB_HOST = os.environ.get('DB_HOST', 'localhost')
DB_PORT = os.environ.get('DB_PORT', '5432')
DB_NAME = os.environ.get('DB_NAME', 'terapia')
DB_USER = os.environ.get('DB_USER', 'terapia_user')
DB_PASSWORD = os.environ['DB_PASSWORD']
app.secret_key = os.environ['SECRET_KEY']

# MongoDB guarda lo clinico y variable: cuestionarios, sus aplicaciones, bitacoras emocionales y notas.
# MongoClient no se conecta hasta la primera consulta; si Mongo no responde en 3 s se muestra un error.
MONGO_URI = os.environ.get('MONGO_URI', 'mongodb://localhost:27017')
MONGO_DB = os.environ.get('MONGO_DB', 'alma')
mongo = MongoClient(MONGO_URI, serverSelectionTimeoutMS=3000)[MONGO_DB]


def conectar():
  conexion = psycopg.connect(
    host=DB_HOST,
    port=DB_PORT,
    dbname=DB_NAME,
    user=DB_USER,
    password=DB_PASSWORD
  )
  # Le dice a la base que usuario esta conectado; los triggers de bitacora lo leen con fn_usuario_actual()
  if 'id_usuario' in session:
    cur = conexion.cursor()
    cur.execute("SELECT set_config('app.id_usuario', %s, false)", (str(session['id_usuario']),))
    cur.close()
  return conexion


# Inicio de sesion, roles y manejo de errores

# Revisa que haya una sesion iniciada y, si se dan roles, que el usuario tenga uno de ellos.
# Regresa la redireccion que toca, o None si puede pasar.
def revisar_acceso(roles):
  if 'id_usuario' not in session:
    flash('Inicia sesión para continuar.', 'aviso')
    return redirect(url_for('login'))
  if roles and session['rol'] not in roles:
    flash('Tu usuario no tiene acceso a esa sección.', 'error')
    return redirect(url_for('principal'))
  return None


# Un terapeuta solo trabaja con sus pacientes: los SP y funciones reciben su id.
# Para administrador y recepcion se manda NULL, que significa "todos".
def filtro_terapeuta():
  if session['rol'] == 'terapeuta':
    return session['id_terapeuta']
  return None


# La informacion clinica (objetivos, acuerdos, actividades, notas) solo la ven terapeuta y administrador;
# recepcion maneja lo administrativo (datos del paciente y agenda)
def ve_clinico():
  return session['rol'] in ['terapeuta', 'administrador']


# Pregunta a la base (fn_puede_ver_paciente) si el usuario puede ver a ese paciente
def puede_ver_paciente(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT fn_puede_ver_paciente(%s, %s)", (filtro_terapeuta(), id_paciente))
  puede = cur.fetchone()[0]
  cur.close()
  conexion.close()
  return puede


# Ejecuta un CALL que modifica datos dentro de una transaccion.
# Si todo sale bien hace commit; si el SP lanza un RAISE EXCEPTION (o falla otra cosa) hace rollback, asi no queda nada a medias, y muestra el error.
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


@app.errorhandler(PyMongoError)
def sin_mongo(error):
  return render_template('error.html', Titulo='Sin conexión con MongoDB',
                         Mensaje='Revisa que MongoDB esté encendido y que MONGO_URI sea correcta.'), 503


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
  registrar_acceso('LOGIN')
  return redirect(url_for('principal'))


# Anota en la bitacora la entrada o salida del usuario de la sesion (sp_registraacceso)
def registrar_acceso(operacion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_registraacceso(%s, %s)", (session['id_usuario'], operacion))
  conexion.commit()
  cur.close()
  conexion.close()


@app.route('/logout', methods=['POST'])
def logout():
  if 'id_usuario' in session:
    registrar_acceso('LOGOUT')
  session.clear()
  flash('Sesión cerrada.', 'exito')
  return redirect(url_for('login'))


# Validaciones del lado del servidor (el navegador tambien valida con static/js/validaciones.js, pero eso se puede saltar)
# Un telefono tiene de 7 a 20 caracteres: digitos, espacios, +, - y parentesis
def telefono_valido(telefono):
  if len(telefono) < 7 or len(telefono) > 20:
    return False
  for caracter in telefono:
    if caracter not in '0123456789 +()-':
      return False
  return True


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
  if formulario['telefono'] and not telefono_valido(formulario['telefono']):
    errores.append('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).')
  if formulario['telefono_emergencia'] and not telefono_valido(formulario['telefono_emergencia']):
    errores.append('El teléfono de emergencia no tiene un formato válido.')
  return errores


def validar_terapeuta(formulario):
  errores = []
  if not formulario['nombres'].strip() or not formulario['apellidos'].strip():
    errores.append('Nombres y apellidos son obligatorios.')
  if not formulario['cedula_profesional'].strip():
    errores.append('La cédula profesional es obligatoria.')
  if formulario['telefono'] and not telefono_valido(formulario['telefono']):
    errores.append('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).')
  return errores


def mostrar_errores(errores):
  for error in errores:
    flash(error, 'error')



# Listas para los <select> de los formularios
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


# Inicio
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


# Pacientes

# Lista de pacientes con busqueda por nombre o codigo
@app.route('/pacientes')
def pacientes():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  busqueda = request.args.get('q', '').strip()

  conexion = conectar()
  cur = conexion.cursor()

  # Si no hay busqueda se manda NULL y el SP no filtra; un terapeuta solo recibe a sus pacientes
  cur.execute("CALL sp_obtenerpacientes(%s, %s, NULL)", (busqueda or None, filtro_terapeuta()))
  cur.execute("FETCH ALL FROM cursor_pacientes")
  Pacientes = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('registros.html', Pacientes=Pacientes, Busqueda=busqueda)


# Formulario para registrar un paciente (necesita la lista de terapeutas)
@app.route('/insertar')
def insertar():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  return render_template('insertar.html', Terapeutas=obtener_terapeutas_activos())


@app.route('/registra', methods=['POST'])
def registra():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  errores = validar_paciente(request.form)
  if request.form['id_terapeuta'] == '':
    errores.append('Elige un terapeuta.')
  if errores:
    mostrar_errores(errores)
    return redirect(url_for('insertar'))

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

  if ejecutar("CALL sp_insertapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, terapeuta),
              'Paciente registrado.'):
    return redirect(url_for('pacientes'))
  # si el SP rechazo el registro (un duplicado) se regresa al formulario
  return redirect(url_for('insertar'))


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

  if ejecutar("CALL sp_actualizapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (id_paciente, nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg),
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
  # Aunque escriba la URL a mano, un terapeuta no abre el expediente de un paciente que no es suyo
  if not puede_ver_paciente(id_paciente):
    flash('Solo puedes ver el expediente de tus pacientes asignados.', 'error')
    return redirect(url_for('pacientes'))
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_paciente")
  Paciente = cur.fetchone()

  cur.execute("SELECT * FROM v_sesiones_paciente WHERE id_paciente = %s", (id_paciente,))
  Sesiones = cur.fetchall()

  # La informacion clinica (objetivos y acuerdos) no la ve recepcion: solo terapeuta y administrador
  Objetivos = None
  Acuerdos = None
  if ve_clinico():
    cur.execute("CALL sp_objetivospaciente(%s, NULL)", (id_paciente,))
    cur.execute("FETCH ALL FROM cursor_objetivos")
    Objetivos = cur.fetchall()

    cur.execute("CALL sp_acuerdospaciente(%s, NULL)", (id_paciente,))
    cur.execute("FETCH ALL FROM cursor_acuerdos")
    Acuerdos = cur.fetchall()

  cur.close()
  conexion.close()

  if Paciente is None:
    return no_encontrado()

  # Seguimiento longitudinal de cuestionarios (MongoDB): las aplicaciones del paciente de cada
  # cuestionario, de la primera a la ultima, con su cambio
  Seguimiento = None
  if ve_clinico():
    Seguimiento = []
    for cuestionario in mongo.cuestionarios.find({'activo': True}):
      aplicaciones = list(mongo.aplicaciones_cuestionario.find(
        {'id_paciente': id_paciente, 'cuestionario': cuestionario['_id']}).sort('fecha', 1))
      Seguimiento.append((cuestionario, seguimiento(aplicaciones, cuestionario)))

  # Bitacora emocional (MongoDB): los ultimos 10 registros, del mas reciente al mas antiguo
  Bitacoras = None
  if ve_clinico():
    Bitacoras = list(mongo.bitacoras_emocionales.find({'id_paciente': id_paciente}).sort('fecha', -1).limit(10))

  # Datos para las graficas de Highcharts del expediente
  # Linea: una serie por cuestionario con sus puntuaciones en orden (aplicacion 1, 2, 3...)
  series_puntuaciones = []
  categorias_aplicaciones = []
  categorias_objetivos = []
  valores_objetivos = []
  if Seguimiento is not None:
    for cuestionario, filas in Seguimiento:
      if cuestionario['direccion'] == 'menor_es_mejor':
        nombre = cuestionario['_id'] + ' (menor es mejor)'
      else:
        nombre = cuestionario['_id'] + ' (mayor es mejor)'
      series_puntuaciones.append({'name': nombre, 'data': [fila['puntuacion'] for fila in filas]})
      while len(categorias_aplicaciones) < len(filas):
        categorias_aplicaciones.append('Aplicación ' + str(len(categorias_aplicaciones) + 1))
    # Barras: porcentaje de avance de cada objetivo (objetivo[6] viene de fn_porcentaje_avance)
    for objetivo in Objetivos:
      categorias_objetivos.append(objetivo[1])
      valores_objetivos.append(float(objetivo[6]))

  return render_template('expediente.html', Paciente=Paciente, Sesiones=Sesiones,
                         Objetivos=Objetivos, Acuerdos=Acuerdos, Seguimiento=Seguimiento,
                         Bitacoras=Bitacoras, EstadosEmocionales=ESTADOS_EMOCIONALES,
                         series_puntuaciones=series_puntuaciones, categorias_aplicaciones=categorias_aplicaciones,
                         categorias_objetivos=categorias_objetivos, valores_objetivos=valores_objetivos)


# Registra el valor observado de un objetivo (el trigger actualiza el objetivo)
@app.route('/registra_avance', methods=['POST'])
def registra_avance():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_paciente = request.form['id_paciente']
  if not puede_ver_paciente(id_paciente):
    flash('Solo puedes registrar avances de tus pacientes.', 'error')
    return redirect(url_for('pacientes'))
  ejecutar("CALL sp_registraavance(%s, %s, %s)",
           (id_paciente, request.form['id_objetivo'], request.form['valor']), 'Avance registrado.')
  return redirect(url_for('expediente', id_paciente=id_paciente))


# Cuestionarios (MongoDB)

def obtener_paciente(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_obtenerpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_paciente")
  Paciente = cur.fetchone()
  cur.close()
  conexion.close()
  return Paciente


# El resultado es el rango del cuestionario donde cae la puntuacion (los rangos vienen en el documento)
def interpretar(cuestionario, puntuacion):
  for rango in cuestionario['rangos']:
    if rango['minimo'] <= puntuacion <= rango['maximo']:
      return rango['resultado']
  return 'Fuera de rango'


# Algoritmo de cambio longitudinal: compara cada aplicacion contra la anterior y contra la primera.
#   cambio = puntuacion actual - puntuacion anterior     cambio % = cambio / anterior * 100
# Si la escala es "menor_es_mejor", bajar es mejorar. Un cambio es relevante cuando su tamano llega
# al umbral que define el propio cuestionario (cambio_relevante).
def seguimiento(aplicaciones, cuestionario):
  filas = []
  primera = None
  anterior = None
  for aplicacion in aplicaciones:
    puntuacion = aplicacion['puntuacion']
    fila = {'fecha': aplicacion['fecha'].strftime('%d/%m/%Y'), 'puntuacion': puntuacion,
            'resultado': aplicacion['resultado'], 'responsable': aplicacion['responsable'],
            'cambio_anterior': None, 'pct_anterior': None, 'cambio_primera': None, 'pct_primera': None,
            'tendencia': '', 'relevante': False}
    if anterior is None:
      primera = puntuacion
    else:
      cambio = puntuacion - anterior
      fila['cambio_anterior'] = cambio
      fila['cambio_primera'] = puntuacion - primera
      if anterior > 0:
        fila['pct_anterior'] = round(cambio * 100 / anterior, 1)
      if primera > 0:
        fila['pct_primera'] = round((puntuacion - primera) * 100 / primera, 1)
      if cuestionario['direccion'] == 'menor_es_mejor':
        mejora = cambio < 0
      else:
        mejora = cambio > 0
      if cambio == 0:
        fila['tendencia'] = 'Sin cambio'
      elif mejora:
        fila['tendencia'] = 'Mejora'
      else:
        fila['tendencia'] = 'Empeora'
      fila['relevante'] = abs(cambio) >= cuestionario['cambio_relevante']
    anterior = puntuacion
    filas.append(fila)
  return filas


# Formulario del cuestionario, armado con las preguntas y opciones del documento de MongoDB
@app.route('/cuestionario/<int:id_paciente>/<clave>')
def cuestionario(id_paciente, clave):
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  if not puede_ver_paciente(id_paciente):
    flash('Solo puedes aplicar cuestionarios a tus pacientes.', 'error')
    return redirect(url_for('pacientes'))
  Cuestionario = mongo.cuestionarios.find_one({'_id': clave, 'activo': True})
  Paciente = obtener_paciente(id_paciente)
  if Cuestionario is None or Paciente is None:
    return no_encontrado()

  # Sesiones del paciente (PostgreSQL) para ligar la aplicacion a una sesion
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT * FROM v_sesiones_paciente WHERE id_paciente = %s AND estado IN ('en_curso', 'cerrada') LIMIT 10",
              (id_paciente,))
  Sesiones = cur.fetchall()
  cur.close()
  conexion.close()

  return render_template('cuestionario.html', Cuestionario=Cuestionario, Paciente=Paciente, Sesiones=Sesiones)


# Algoritmo de puntuacion: recorre las preguntas, toma el valor de la opcion elegida, los suma
# y busca el resultado en los rangos. Cada aplicacion se guarda como un documento nuevo.
@app.route('/aplica_cuestionario', methods=['POST'])
def aplica_cuestionario():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_paciente = int(request.form['id_paciente'])
  clave = request.form['clave']
  if not puede_ver_paciente(id_paciente):
    flash('Solo puedes aplicar cuestionarios a tus pacientes.', 'error')
    return redirect(url_for('pacientes'))
  Cuestionario = mongo.cuestionarios.find_one({'_id': clave, 'activo': True})
  Paciente = obtener_paciente(id_paciente)
  if Cuestionario is None or Paciente is None:
    return no_encontrado()

  puntuacion = 0
  respuestas = []
  for pregunta in Cuestionario['preguntas']:
    # Cada pregunta llega como p1, p2, ... con el valor de la opcion elegida
    texto = request.form.get('p' + str(pregunta['numero']), '')
    opcion = None
    for posible in pregunta['opciones']:
      if str(posible['valor']) == texto:
        opcion = posible
    if opcion is None:
      flash('Contesta todas las preguntas.', 'error')
      return redirect(url_for('cuestionario', id_paciente=id_paciente, clave=clave))
    puntuacion = puntuacion + opcion['valor']
    respuestas.append({'numero': pregunta['numero'], 'pregunta': pregunta['texto'],
                       'respuesta': opcion['texto'], 'valor': opcion['valor']})

  resultado = interpretar(Cuestionario, puntuacion)
  id_sesion = request.form.get('id_sesion') or None
  if id_sesion:
    id_sesion = int(id_sesion)

  mongo.aplicaciones_cuestionario.insert_one({
    'id_paciente': id_paciente,
    'codigo_paciente': Paciente[11],
    'id_sesion': id_sesion,
    'cuestionario': Cuestionario['_id'],
    'nombre': Cuestionario['nombre'],
    'version': Cuestionario['version'],
    'fecha': datetime.now(),
    'respuestas': respuestas,
    'puntuacion': puntuacion,
    'puntuacion_maxima': Cuestionario['puntuacion_maxima'],
    'resultado': resultado,
    'responsable': session['usuario'],
    'id_usuario': session['id_usuario']
  })
  flash('Cuestionario guardado: ' + str(puntuacion) + ' de ' + str(Cuestionario['puntuacion_maxima'])
        + ' (' + resultado + ').', 'exito')
  return redirect(url_for('expediente', id_paciente=id_paciente))


# Bitacora emocional (MongoDB): estado, intensidad, situacion, comentario y etiquetas
ESTADOS_EMOCIONALES = ['Ansioso', 'Triste', 'Cansado', 'Tranquilo', 'Contento', 'Enojado']


@app.route('/registra_bitacora_emocional', methods=['POST'])
def registra_bitacora_emocional():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_paciente = int(request.form['id_paciente'])
  if not puede_ver_paciente(id_paciente):
    flash('Solo puedes registrar bitácoras de tus pacientes.', 'error')
    return redirect(url_for('pacientes'))
  Paciente = obtener_paciente(id_paciente)
  if Paciente is None:
    return no_encontrado()

  estado = request.form['estado']
  try:
    intensidad = int(request.form['intensidad'])
  except ValueError:
    intensidad = 0
  if estado not in ESTADOS_EMOCIONALES or intensidad < 1 or intensidad > 10:
    flash('Elige un estado y una intensidad del 1 al 10.', 'error')
    return redirect(url_for('expediente', id_paciente=id_paciente))

  # Las etiquetas llegan separadas por comas y se guardan como arreglo
  etiquetas = []
  for etiqueta in request.form['etiquetas'].split(','):
    if etiqueta.strip():
      etiquetas.append(etiqueta.strip().lower())

  mongo.bitacoras_emocionales.insert_one({
    'id_paciente': id_paciente,
    'codigo_paciente': Paciente[11],
    'fecha': datetime.now(),
    'estado': estado,
    'intensidad': intensidad,
    'situacion': request.form['situacion'].strip(),
    'comentario': request.form['comentario'].strip(),
    'etiquetas': etiquetas,
    'registro': session['usuario']
  })
  flash('Bitácora emocional registrada.', 'exito')
  return redirect(url_for('expediente', id_paciente=id_paciente))


# Terapeutas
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
  return render_template('insertar_terapeuta.html', Areas=obtener_areas())


@app.route('/registra_terapeuta', methods=['POST'])
def registra_terapeuta():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  errores = validar_terapeuta(request.form)
  if errores:
    mostrar_errores(errores)
    return redirect(url_for('insertar_terapeuta'))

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
  return redirect(url_for('insertar_terapeuta'))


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


# Sesiones
@app.route('/sesiones')
def sesiones():
  acceso = revisar_acceso([])
  if acceso:
    return acceso
  # El terapeuta solo ve sus sesiones; los demas ven todas (NULL = sin filtro)
  terapeuta = None
  if session['rol'] == 'terapeuta':
    terapeuta = session['id_terapeuta']
  estado = request.args.get('estado') or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenersesiones(%s, %s, NULL)", (terapeuta, estado))
  cur.execute("FETCH ALL FROM cursor_sesiones")
  Sesiones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('sesiones.html', Sesiones=Sesiones, Estados=obtener_estados_sesion(),
                         FiltroEstado=estado)


# El formulario lista a los pacientes (el mismo SP de la lista de pacientes);
# la plantilla solo muestra los que tienen terapeuta
@app.route('/insertar_sesion')
def insertar_sesion():
  acceso = revisar_acceso(['administrador', 'recepcion'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpacientes(NULL, NULL, NULL)")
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

  # El SP revisa que el paciente tenga terapeuta y que la fecha sea futura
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
  # Un terapeuta solo abre sus propias sesiones (Sesion[14] = id del terapeuta del caso)
  if session['rol'] == 'terapeuta' and Sesion[14] != session['id_terapeuta']:
    flash('Solo puedes ver tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))

  # Actividades de la sesion y objetivos del paciente (para ligar la actividad): solo informacion clinica
  Actividades = None
  Objetivos = None
  if ve_clinico():
    conexion = conectar()
    cur = conexion.cursor()
    cur.execute("CALL sp_actividadessesion(%s, NULL)", (id_sesion,))
    cur.execute("FETCH ALL FROM cursor_actividades")
    Actividades = cur.fetchall()
    cur.execute("CALL sp_objetivospaciente(%s, NULL)", (Sesion[10],))
    cur.execute("FETCH ALL FROM cursor_objetivos")
    Objetivos = cur.fetchall()
    cur.close()
    conexion.close()

  # Nota SOAP de la sesion (MongoDB), si ya existe
  Nota = None
  if ve_clinico():
    Nota = mongo.notas_sesion.find_one({'id_sesion': id_sesion})

  return render_template('sesion.html', Sesion=Sesion, Estados=obtener_estados_sesion(),
                         Modalidades=obtener_modalidades(), Actividades=Actividades,
                         Objetivos=Objetivos, Hoy=date.today().isoformat(), Nota=Nota)


# Revisa que el usuario pueda registrar informacion clinica en esa sesion:
# terapeuta de la sesion o administrador. Regresa la sesion o None.
def sesion_clinica(id_sesion):
  Sesion = obtener_sesion(id_sesion)
  if Sesion is None:
    return None
  if session['rol'] == 'terapeuta' and Sesion[14] != session['id_terapeuta']:
    return None
  return Sesion


@app.route('/registra_actividad', methods=['POST'])
def registra_actividad():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = request.form['id_sesion']
  if sesion_clinica(id_sesion) is None:
    flash('Solo puedes registrar actividades en tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))
  id_objetivo = request.form['id_objetivo'] or None
  descripcion = request.form['descripcion'].strip()
  if not descripcion:
    flash('Escribe la actividad.', 'error')
  else:
    ejecutar("CALL sp_insertaactividad(%s, %s, %s)", (id_sesion, id_objetivo, descripcion),
             'Actividad registrada.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


@app.route('/registra_acuerdo', methods=['POST'])
def registra_acuerdo():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = request.form['id_sesion']
  if sesion_clinica(id_sesion) is None:
    flash('Solo puedes registrar acuerdos en tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))
  descripcion = request.form['descripcion'].strip()
  if not descripcion:
    flash('Escribe el acuerdo.', 'error')
  else:
    ejecutar("CALL sp_insertaacuerdo(%s, %s, %s)",
             (id_sesion, descripcion, request.form['fecha_limite']), 'Acuerdo registrado.')
  return redirect(url_for('sesion', id_sesion=id_sesion))


# Nota de sesion SOAP (MongoDB): Subjetivo, Objetivo, Analisis y Plan.
#
# Algoritmo de resumen (simulado, sin IA real): arma un borrador con los datos estructurados
#   S = motivo de la sesion + lo que dice el paciente en la transcripcion (lineas "Paciente:")
#   O = actividades de la sesion (PostgreSQL) + ultimo registro emocional y ultima escala (MongoDB)
#   A = avance de cada objetivo del plan (PostgreSQL, fn_porcentaje_avance)
#   P = acuerdos de esta sesion (PostgreSQL)
# El terapeuta lo revisa, puede guardar nuevas versiones y al final lo aprueba; aprobada ya no cambia.
def borrador_soap(Sesion, transcripcion):
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("CALL sp_actividadessesion(%s, NULL)", (Sesion[0],))
  cur.execute("FETCH ALL FROM cursor_actividades")
  Actividades = cur.fetchall()
  cur.execute("CALL sp_objetivospaciente(%s, NULL)", (Sesion[10],))
  cur.execute("FETCH ALL FROM cursor_objetivos")
  Objetivos = cur.fetchall()
  cur.execute("CALL sp_acuerdospaciente(%s, NULL)", (Sesion[10],))
  cur.execute("FETCH ALL FROM cursor_acuerdos")
  Acuerdos = cur.fetchall()
  cur.close()
  conexion.close()

  dice = []
  for linea in transcripcion.splitlines():
    if linea.strip().lower().startswith('paciente:'):
      dice.append(linea.strip()[9:].strip())
  subjetivo = 'Motivo de la sesión: ' + (Sesion[7] or 'seguimiento') + '.'
  if dice:
    subjetivo = subjetivo + ' El paciente refiere: ' + ' '.join(dice)

  objetivo = 'Actividades realizadas:'
  for actividad in Actividades:
    objetivo = objetivo + '\n- ' + actividad[0]
  if not Actividades:
    objetivo = objetivo + ' ninguna registrada.'
  ultima_bitacora = mongo.bitacoras_emocionales.find_one({'id_paciente': Sesion[10]}, sort=[('fecha', -1)])
  if ultima_bitacora:
    objetivo = objetivo + '\nÚltimo registro emocional: ' + ultima_bitacora['estado'] + ', ' \
               + str(ultima_bitacora['intensidad']) + '/10 (' + ultima_bitacora['fecha'].strftime('%d/%m/%Y') + ').'
  ultima_escala = mongo.aplicaciones_cuestionario.find_one({'id_paciente': Sesion[10]}, sort=[('fecha', -1)])
  if ultima_escala:
    objetivo = objetivo + '\nÚltima escala ' + ultima_escala['cuestionario'] + ': ' + str(ultima_escala['puntuacion']) \
               + ' de ' + str(ultima_escala['puntuacion_maxima']) + ' (' + ultima_escala['resultado'] + ').'

  analisis = 'Avance de los objetivos del plan:'
  for objetivo_plan in Objetivos:
    analisis = analisis + '\n- ' + objetivo_plan[1] + ': ' + str(objetivo_plan[6]) + ' % (' + objetivo_plan[8] + ')'
  if not Objetivos:
    analisis = analisis + ' no tiene plan vigente.'

  plan = 'Acuerdos de esta sesión:'
  for acuerdo in Acuerdos:
    if acuerdo[1] == Sesion[1]:
      plan = plan + '\n- ' + acuerdo[0] + ' (para el ' + (acuerdo[2] or '-') + ')'
  plan = plan + '\nPróxima acción: programar la siguiente sesión de seguimiento.'

  return {'subjetivo': subjetivo, 'objetivo': objetivo, 'analisis': analisis, 'plan': plan}


@app.route('/genera_nota', methods=['POST'])
def genera_nota():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = int(request.form['id_sesion'])
  Sesion = sesion_clinica(id_sesion)
  if Sesion is None:
    flash('Solo puedes escribir notas de tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))
  if Sesion[8] not in ['en_curso', 'cerrada']:
    flash('La nota se genera cuando la sesión está en curso o cerrada.', 'error')
    return redirect(url_for('sesion', id_sesion=id_sesion))
  if mongo.notas_sesion.find_one({'id_sesion': id_sesion}) is not None:
    flash('La sesión ya tiene nota.', 'error')
    return redirect(url_for('sesion', id_sesion=id_sesion))

  transcripcion = request.form['transcripcion'].strip()
  mongo.notas_sesion.insert_one({
    'id_sesion': id_sesion,
    'id_paciente': Sesion[10],
    'codigo_paciente': Sesion[12],
    'estado': 'borrador',
    'transcripcion': transcripcion,
    'versiones': [{'numero': 1, 'fecha': datetime.now(), 'usuario': session['usuario'],
                   'origen': 'Borrador automático', 'soap': borrador_soap(Sesion, transcripcion)}]
  })
  flash('Borrador SOAP generado. Revísalo antes de aprobarlo.', 'exito')
  return redirect(url_for('sesion', id_sesion=id_sesion))


# Cada vez que el terapeuta corrige la nota se agrega una version nueva ($push); las anteriores se conservan.
# El filtro estado = 'borrador' hace que una nota aprobada no se pueda cambiar.
@app.route('/guarda_nota', methods=['POST'])
def guarda_nota():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = int(request.form['id_sesion'])
  if sesion_clinica(id_sesion) is None:
    flash('Solo puedes escribir notas de tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))
  Nota = mongo.notas_sesion.find_one({'id_sesion': id_sesion})
  if Nota is None:
    return no_encontrado()

  soap = {'subjetivo': request.form['subjetivo'].strip(), 'objetivo': request.form['objetivo'].strip(),
          'analisis': request.form['analisis'].strip(), 'plan': request.form['plan'].strip()}
  version = {'numero': len(Nota['versiones']) + 1, 'fecha': datetime.now(), 'usuario': session['usuario'],
             'origen': 'Edición del terapeuta', 'soap': soap}
  resultado = mongo.notas_sesion.update_one({'id_sesion': id_sesion, 'estado': 'borrador'},
                                            {'$push': {'versiones': version}})
  if resultado.matched_count == 0:
    flash('La nota ya está aprobada y no se puede modificar.', 'error')
  else:
    flash('Nota guardada (versión ' + str(version['numero']) + ').', 'exito')
  return redirect(url_for('sesion', id_sesion=id_sesion))


@app.route('/aprueba_nota', methods=['POST'])
def aprueba_nota():
  acceso = revisar_acceso(['administrador', 'terapeuta'])
  if acceso:
    return acceso
  id_sesion = int(request.form['id_sesion'])
  if sesion_clinica(id_sesion) is None:
    flash('Solo puedes aprobar notas de tus propias sesiones.', 'error')
    return redirect(url_for('sesiones'))
  resultado = mongo.notas_sesion.update_one(
    {'id_sesion': id_sesion, 'estado': 'borrador'},
    {'$set': {'estado': 'aprobada', 'aprobada_por': session['usuario'], 'fecha_aprobacion': datetime.now()}})
  if resultado.matched_count == 0:
    flash('La nota no existe o ya estaba aprobada.', 'error')
  else:
    flash('Nota aprobada: ya no se puede modificar.', 'exito')
  return redirect(url_for('sesion', id_sesion=id_sesion))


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


# Consultas: JOINs, agregaciones, subconsultas, CTE y funciones de ventana

# Cada consulta es una vista de 05_vistas.sql: (vista, tecnica, titulo, explicacion, columnas)
CONSULTAS = [
  ('v_sesiones_detalle', 'INNER JOIN (5 tablas)', 'Sesiones con su paciente, terapeuta y área',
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
  ('v_ranking_terapeutas', 'ROW_NUMBER, RANK y DENSE_RANK', 'Ranking de terapeutas (90 días)',
   'ROW_NUMBER numera las filas; RANK repite el lugar en un empate y se salta los siguientes (1, 2, 2, 4); DENSE_RANK repite sin saltarse (1, 2, 2, 3).',
   ['ROW_NUMBER', 'RANK', 'DENSE_RANK', 'Terapeuta', 'Área', 'Sesiones cerradas']),
  ('v_evolucion_objetivos', 'LAG, LEAD y AVG OVER', 'Evolución de cada objetivo',
   'Por cada objetivo (PARTITION BY) y en orden de fecha: LAG trae el valor anterior, LEAD el siguiente y AVG OVER el promedio acumulado. Solo el código del paciente.',
   ['Código', 'Objetivo', 'Fecha', 'Valor', 'Anterior', 'Cambio', 'Siguiente', 'Promedio acumulado']),
  ('v_sesiones_acumuladas', 'SUM OVER', 'Sesiones cerradas por mes y acumulado',
   'GROUP BY cuenta las sesiones de cada mes y SUM(...) OVER (ORDER BY mes) las va sumando mes tras mes.',
   ['Año', 'Mes', 'Sesiones cerradas', 'Acumulado']),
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


# Bitacora: quien hizo cada operacion (solo el administrador)
@app.route('/bitacora')
def bitacora():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  tabla = request.args.get('tabla') or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerbitacora(%s, NULL)", (tabla,))
  cur.execute("FETCH ALL FROM cursor_bitacora")
  Movimientos = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('bitacora.html', Movimientos=Movimientos, Filtro=tabla,
                         Tablas=['pacientes', 'sesiones', 'usuarios'])


# Tablero ejecutivo (solo administrador): indicadores agregados con Highcharts, sin nombres de pacientes.
# Igual que en el ejercicio de clase: la ruta arma los datos y la plantilla los pasa a Highcharts con tojson.
def leer_fechas():
  fecha_inicial = request.args.get('fecha_inicial', str(date.today().year) + '-01-01')
  fecha_final = request.args.get('fecha_final', str(date.today().year) + '-12-31')
  return fecha_inicial, fecha_final


@app.route('/tablero')
def tablero():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  fecha_inicial, fecha_final = leer_fechas()

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("SELECT * FROM v_indicadores")
  Indicadores = cur.fetchone()

  # Pastel: sesiones por estado entre las dos fechas (funcion fn_sesiones_estado)
  cur.execute("SELECT * FROM fn_sesiones_estado(%s::date, %s::date)", (fecha_inicial, fecha_final))
  datos_estados = [{'name': fila[0], 'y': fila[1]} for fila in cur.fetchall()]

  # Columnas: sesiones cerradas por mes, de los anios que cubren las fechas (vista v_sesiones_acumuladas)
  cur.execute("SELECT anio, mes, sesiones_cerradas FROM v_sesiones_acumuladas "
              "WHERE anio BETWEEN EXTRACT(YEAR FROM %s::date) AND EXTRACT(YEAR FROM %s::date)",
              (fecha_inicial, fecha_final))
  meses = cur.fetchall()
  categorias_meses = [fila[1] + ' ' + str(fila[0]) for fila in meses]
  valores_meses = [fila[2] for fila in meses]

  # Barras: adherencia por terapeuta (vista v_adherencia_terapeuta, hecha con una CTE)
  cur.execute("SELECT terapeuta, adherencia_pct FROM v_adherencia_terapeuta")
  adherencia = cur.fetchall()
  categorias_terapeutas = [fila[0] for fila in adherencia]
  valores_adherencia = [float(fila[1]) for fila in adherencia]

  cur.close()
  conexion.close()

  # Columnas: intensidad emocional promedio por estado (MongoDB). Python suma y cuenta por estado.
  suma = {}
  cuenta = {}
  for registro in mongo.bitacoras_emocionales.find({}, {'estado': 1, 'intensidad': 1}):
    estado = registro['estado']
    suma[estado] = suma.get(estado, 0) + registro['intensidad']
    cuenta[estado] = cuenta.get(estado, 0) + 1
  categorias_emociones = ESTADOS_EMOCIONALES
  valores_emociones = []
  for estado in categorias_emociones:
    if cuenta.get(estado):
      valores_emociones.append(round(suma[estado] / cuenta[estado], 1))
    else:
      valores_emociones.append(0)

  return render_template('tablero.html', Indicadores=Indicadores, fecha_inicial=fecha_inicial,
                         fecha_final=fecha_final, datos_estados=datos_estados,
                         categorias_meses=categorias_meses, valores_meses=valores_meses,
                         categorias_terapeutas=categorias_terapeutas, valores_adherencia=valores_adherencia,
                         categorias_emociones=categorias_emociones, valores_emociones=valores_emociones)


# Reportes descargables: se arma un CSV en memoria con el modulo csv y se regresa como archivo.
# El '\ufeff' al inicio hace que Excel muestre bien los acentos.
def respuesta_csv(nombre_archivo, encabezados, filas):
  salida = io.StringIO()
  escritor = csv.writer(salida)
  escritor.writerow(encabezados)
  escritor.writerows(filas)
  return Response('\ufeff' + salida.getvalue(), mimetype='text/csv',
                  headers={'Content-Disposition': 'attachment; filename=' + nombre_archivo})


# Sesiones entre las fechas del filtro, anonimizadas (vista v_reporte_sesiones: solo el codigo del paciente)
@app.route('/reporte_sesiones')
def reporte_sesiones():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  fecha_inicial, fecha_final = leer_fechas()
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT * FROM v_reporte_sesiones WHERE fecha BETWEEN %s::date AND %s::date",
              (fecha_inicial, fecha_final))
  Filas = cur.fetchall()
  cur.close()
  conexion.close()
  return respuesta_csv('sesiones_' + fecha_inicial + '_' + fecha_final + '.csv',
                       ['Codigo paciente', 'Area', 'Fecha', 'Hora', 'Numero de sesion', 'Modalidad', 'Estado', 'Duracion (min)'],
                       Filas)


@app.route('/reporte_adherencia')
def reporte_adherencia():
  acceso = revisar_acceso(['administrador'])
  if acceso:
    return acceso
  conexion = conectar()
  cur = conexion.cursor()
  cur.execute("SELECT * FROM v_adherencia_terapeuta")
  Filas = cur.fetchall()
  cur.close()
  conexion.close()
  return respuesta_csv('adherencia_terapeutas.csv',
                       ['Terapeuta', 'Sesiones programadas', 'Sesiones asistidas', 'Adherencia %'], Filas)
