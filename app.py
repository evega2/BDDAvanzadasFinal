from flask import Flask, request, render_template, redirect, url_for
import psycopg

app = Flask(__name__)

# configuracion de base de datos
DB_HOST = 'localhost'
DB_USER = 'terapia_user'
DB_PASSWORD = 'terapia2026'
DB_NAME = 'terapia'


def conectar():
  return psycopg.connect(
    host=DB_HOST,
    dbname=DB_NAME,
    user=DB_USER,
    password=DB_PASSWORD
  )


# =====================================================================
# Inicio: indicadores, proximas sesiones y pendientes
# =====================================================================
@app.route('/')
def principal():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_resumeninicio(NULL)")
  cur.execute("FETCH ALL FROM cursor_inicio")
  Resumen = cur.fetchone()

  cur.execute("CALL sp_proximassesiones(NULL)")
  cur.execute("FETCH ALL FROM cursor_proximas")
  Proximas = cur.fetchall()

  # Un SP por cada tipo de pendiente
  cur.execute("CALL sp_pendsesiones(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendsesiones")
  PendSesiones = cur.fetchall()

  cur.execute("CALL sp_pendsinsesion(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendsinsesion")
  PendSinSesion = cur.fetchall()

  cur.execute("CALL sp_pendacuerdos(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendacuerdos")
  PendAcuerdos = cur.fetchall()

  cur.execute("CALL sp_pendsinplan(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendsinplan")
  PendSinPlan = cur.fetchall()

  cur.execute("CALL sp_pendplanes(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendplanes")
  PendPlanes = cur.fetchall()

  cur.execute("CALL sp_pendobjetivos(NULL)")
  cur.execute("FETCH ALL FROM cursor_pendobjetivos")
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

# Obtener pacientes
@app.route('/pacientes')
def pacientes():
  conexion = conectar()
  # construimos un cursor
  cur = conexion.cursor()

  # Ejecutamos el Stored Procedure
  cur.execute("CALL sp_obtenerpacientes(NULL)")

  # Recuperamos los datos con el refcursor
  cur.execute("FETCH ALL FROM cursor_pacientes")
  Pacientes = cur.fetchall()

  # Total de pacientes con el parametro OUT del SP
  cur.execute("CALL sp_cuentapacientes(NULL)")
  Total = cur.fetchone()

  # Cerramos cursor y conexion
  cur.close()
  conexion.close()

  return render_template('registros.html', Pacientes=Pacientes, Total=Total)


# Formulario para registrar un paciente
@app.route('/insertar')
def insertar():
  return render_template('insertar.html')


@app.route('/registra', methods=['POST'])
def registra():
  nombres = request.form['nombres']
  apellidos = request.form['apellidos']
  fecha_n = request.form['fecha_nacimiento']
  genero = request.form['genero'] or None
  mail = request.form['email'] or None
  tel = request.form['telefono'] or None
  dir = request.form['direccion'] or None
  contacto = request.form['contacto_emergencia'] or None
  tel_emerg = request.form['telefono_emergencia'] or None
  # el checkbox manda 'true' si se marcó; si no, llega el campo oculto con 'false'
  anonimo = request.form['acepta_anonimo']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertapaciente(%s, %s, %s, %s, %s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, anonimo))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('pacientes'))


# Carga un paciente en el formulario de edicion
@app.route('/editar/<int:id_paciente>', methods=['GET'])
def editar(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_paciente")
  Paciente = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('actualizar.html', Paciente=Paciente)


@app.route('/actualizar', methods=['POST'])
def actualizar():
  id_paciente = request.form['id_paciente']
  nombres = request.form['nombres']
  apellidos = request.form['apellidos']
  fecha_n = request.form['fecha_nacimiento']
  genero = request.form['genero'] or None
  mail = request.form['email'] or None
  tel = request.form['telefono'] or None
  dir = request.form['direccion'] or None
  contacto = request.form['contacto_emergencia'] or None
  tel_emerg = request.form['telefono_emergencia'] or None
  estado = request.form['estado']

  conexion = conectar()
  cur = conexion.cursor()
  cur.execute(
      """
      CALL sp_actualizapaciente(
          %s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s
      )
      """,
      (id_paciente, nombres, apellidos, fecha_n, genero, mail, tel, dir, contacto, tel_emerg, estado)
  )
  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('pacientes'))


@app.route('/borrar/<int:id_paciente>', methods=['POST'])
def borrar(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_borrapaciente(%s)", (id_paciente,))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('pacientes'))


# Expediente: resumen, objetivos del plan vigente, acuerdos e historial de sesiones.
# Son varios SP en la misma conexion; cada uno abre su propio cursor.
@app.route('/expediente/<int:id_paciente>')
def expediente(id_paciente):
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_resumenpaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_resumen")
  Resumen = cur.fetchone()

  cur.execute("CALL sp_objetivospaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_objetivos")
  Objetivos = cur.fetchall()

  # las 10 sesiones mas recientes y, aparte, las anteriores
  cur.execute("CALL sp_sesionespaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_sesionespaciente")
  Sesiones = cur.fetchall()

  cur.execute("CALL sp_sesionesanteriores(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_sesionesanteriores")
  Anteriores = cur.fetchall()

  # sesiones cerradas para el formulario de acuerdos
  cur.execute("CALL sp_sesionescerradas(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_sesionescerradas")
  Cerradas = cur.fetchall()

  cur.execute("CALL sp_acuerdospaciente(%s, NULL)", (id_paciente,))
  cur.execute("FETCH ALL FROM cursor_acuerdos")
  Acuerdos = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('expediente.html', Resumen=Resumen, Objetivos=Objetivos,
                         Sesiones=Sesiones, Anteriores=Anteriores,
                         Cerradas=Cerradas, Acuerdos=Acuerdos)


# Registra una nueva medicion de un objetivo desde el expediente
@app.route('/avance_objetivo/<int:id_objetivo>', methods=['POST'])
def avance_objetivo(id_objetivo):
  valor = request.form['valor_actual']
  id_paciente = request.form['id_paciente']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_actualizaobjetivo(%s, %s)", (id_objetivo, valor))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('expediente', id_paciente=id_paciente))


# Agrega un acuerdo (tarea) a una sesion cerrada del paciente
@app.route('/registra_acuerdo', methods=['POST'])
def registra_acuerdo():
  id_paciente = request.form['id_paciente']
  id_sesion = request.form['id_sesion']
  descripcion = request.form['descripcion']
  fecha_limite = request.form['fecha_limite'] or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertaacuerdo(%s, %s, %s)", (id_sesion, descripcion, fecha_limite))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('expediente', id_paciente=id_paciente))


# Marca un acuerdo como cumplido o cancelado
@app.route('/estado_acuerdo/<int:id_acuerdo>', methods=['POST'])
def estado_acuerdo(id_acuerdo):
  id_paciente = request.form['id_paciente']
  estado = request.form['estado']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_actualizaacuerdo(%s, %s)", (id_acuerdo, estado))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('expediente', id_paciente=id_paciente))


# =====================================================================
# Terapeutas
# =====================================================================
@app.route('/terapeutas')
def terapeutas():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerterapeutas(NULL)")
  cur.execute("FETCH ALL FROM cursor_terapeutas")
  Terapeutas = cur.fetchall()

  cur.execute("CALL sp_cuentaterapeutas(NULL)")
  Total = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('terapeutas.html', Terapeutas=Terapeutas, Total=Total)


# El formulario necesita la lista de areas para el <select>
@app.route('/insertar_terapeuta')
def insertar_terapeuta():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerareas(NULL)")
  cur.execute("FETCH ALL FROM cursor_areas")
  Areas = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_terapeuta.html', Areas=Areas)


@app.route('/registra_terapeuta', methods=['POST'])
def registra_terapeuta():
  nombres = request.form['nombres']
  apellidos = request.form['apellidos']
  cedula = request.form['cedula_profesional']
  mail = request.form['email'] or None
  tel = request.form['telefono'] or None
  area = request.form['id_area']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertaterapeuta(%s, %s, %s, %s, %s, %s)",
              (nombres, apellidos, cedula, mail, tel, area))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('terapeutas'))


# =====================================================================
# Asignaciones terapeuta-paciente
# =====================================================================
@app.route('/asignaciones')
def asignaciones():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_casosactivos(NULL)")
  cur.execute("FETCH ALL FROM cursor_casosactivos")
  Activos = cur.fetchall()

  cur.execute("CALL sp_casoscerrados(NULL)")
  cur.execute("FETCH ALL FROM cursor_casoscerrados")
  Cerrados = cur.fetchall()

  # sp_cuentacasos devuelve dos parametros OUT: activos y cerrados
  cur.execute("CALL sp_cuentacasos(NULL, NULL)")
  Total = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('asignaciones.html', Activos=Activos, Cerrados=Cerrados, Total=Total)


# El formulario necesita dos listas: pacientes sin asignacion y terapeutas activos
@app.route('/insertar_asignacion')
def insertar_asignacion():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_pacientessinasignacion(NULL)")
  cur.execute("FETCH ALL FROM cursor_sinasignacion")
  Pacientes = cur.fetchall()

  cur.execute("CALL sp_terapeutasactivos(NULL)")
  cur.execute("FETCH ALL FROM cursor_terapeutasactivos")
  Terapeutas = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_asignacion.html', Pacientes=Pacientes, Terapeutas=Terapeutas)


@app.route('/registra_asignacion', methods=['POST'])
def registra_asignacion():
  id_paciente = request.form['id_paciente']
  id_terapeuta = request.form['id_terapeuta']
  motivo = request.form['motivo'] or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertaasignacion(%s, %s, %s)", (id_paciente, id_terapeuta, motivo))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('asignaciones'))


@app.route('/finalizar_asignacion/<int:id_asignacion>', methods=['POST'])
def finalizar_asignacion(id_asignacion):
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_finalizaasignacion(%s)", (id_asignacion,))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('asignaciones'))


# =====================================================================
# Planes terapeuticos y objetivos
# =====================================================================
@app.route('/planes')
def planes():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_obtenerplanes(NULL)")
  cur.execute("FETCH ALL FROM cursor_planes")
  Planes = cur.fetchall()

  cur.execute("CALL sp_cuentaplanesvigentes(NULL)")
  Total = cur.fetchone()

  cur.close()
  conexion.close()

  return render_template('planes.html', Planes=Planes, Total=Total)


@app.route('/insertar_plan')
def insertar_plan():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_asignacionessinplan(NULL)")
  cur.execute("FETCH ALL FROM cursor_sinplan")
  Asignaciones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_plan.html', Asignaciones=Asignaciones)


@app.route('/registra_plan', methods=['POST'])
def registra_plan():
  id_asignacion = request.form['id_asignacion']
  objetivo_general = request.form['objetivo_general']
  enfoque = request.form['enfoque'] or None
  fecha_revision = request.form['fecha_revision']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertaplan(%s, %s, %s, %s)",
              (id_asignacion, objetivo_general, enfoque, fecha_revision))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('planes'))


@app.route('/insertar_objetivo')
def insertar_objetivo():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_planesvigentes(NULL)")
  cur.execute("FETCH ALL FROM cursor_planesvigentes")
  Planes = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_objetivo.html', Planes=Planes)


@app.route('/registra_objetivo', methods=['POST'])
def registra_objetivo():
  id_plan = request.form['id_plan']
  descripcion = request.form['descripcion']
  indicador = request.form['indicador']
  inicial = request.form['valor_inicial']
  meta = request.form['valor_meta']
  fecha_obj = request.form['fecha_objetivo'] or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertaobjetivo(%s, %s, %s, %s, %s, %s)",
              (id_plan, descripcion, indicador, inicial, meta, fecha_obj))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('planes'))


# =====================================================================
# Sesiones
# =====================================================================
@app.route('/sesiones')
def sesiones():
  conexion = conectar()
  cur = conexion.cursor()

  # Proximas: los dias y las sesiones de hoy en adelante
  cur.execute("CALL sp_diasproximos(NULL)")
  cur.execute("FETCH ALL FROM cursor_diasproximos")
  DiasProximos = cur.fetchall()

  cur.execute("CALL sp_agendaproximas(NULL)")
  cur.execute("FETCH ALL FROM cursor_agendaproximas")
  Proximas = cur.fetchall()

  cur.execute("CALL sp_cuentaagenda(NULL)")
  Total = cur.fetchone()

  # Ultimos 14 dias
  cur.execute("CALL sp_diaspasados(NULL)")
  cur.execute("FETCH ALL FROM cursor_diaspasados")
  DiasPasados = cur.fetchall()

  cur.execute("CALL sp_agendapasadas(NULL)")
  cur.execute("FETCH ALL FROM cursor_agendapasadas")
  Pasadas = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('sesiones.html', DiasProximos=DiasProximos, Proximas=Proximas, Total=Total,
                         DiasPasados=DiasPasados, Pasadas=Pasadas)


@app.route('/insertar_sesion')
def insertar_sesion():
  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_asignacionesactivas(NULL)")
  cur.execute("FETCH ALL FROM cursor_activas")
  Asignaciones = cur.fetchall()

  cur.close()
  conexion.close()

  return render_template('insertar_sesion.html', Asignaciones=Asignaciones)


@app.route('/registra_sesion', methods=['POST'])
def registra_sesion():
  id_asignacion = request.form['id_asignacion']
  fecha_hora = request.form['fecha_hora']
  duracion = request.form['duracion_min']
  modalidad = request.form['modalidad']
  motivo = request.form['motivo'] or None

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_insertasesion(%s, %s, %s, %s, %s)",
              (id_asignacion, fecha_hora, duracion, modalidad, motivo))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('sesiones'))


@app.route('/estado_sesion/<int:id_sesion>', methods=['POST'])
def estado_sesion(id_sesion):
  estado = request.form['estado']

  conexion = conectar()
  cur = conexion.cursor()

  cur.execute("CALL sp_actualizaestadosesion(%s, %s)", (id_sesion, estado))

  conexion.commit()
  cur.close()
  conexion.close()

  return redirect(url_for('sesiones'))
