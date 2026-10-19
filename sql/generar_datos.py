# =====================================================================
# generar_datos.py
# Genera 03_datos.sql con datos ficticios aleatorios.
# La semilla es fija: con la misma fecha siempre genera los mismos datos.
# Las fechas se calculan desde HOY (el día en que se corre), así que conviene
# volver a generarlo antes de una demostración para que haya sesiones "hoy".
#     python3 generar_datos.py
# Los usuarios se crean SIN contraseña utilizable ('!'); se fijan después con
# fijar_contrasenas.py, para que ninguna contraseña quede escrita en un archivo.
# Los INSERT no llevan los id: la base los asigna (IDENTITY). Por eso
# 03_datos.sql se debe cargar en una base recién creada (ids 1, 2, 3...).
# =====================================================================
import random
from datetime import date, datetime, timedelta

random.seed(2026)
HOY = date.today()

NOMBRES_F = ['Ana', 'María', 'Sofía', 'Valeria', 'Camila', 'Fernanda', 'Daniela', 'Regina',
             'Ximena', 'Andrea', 'Paola', 'Lucía', 'Renata', 'Mariana', 'Gabriela', 'Natalia']
NOMBRES_M = ['Luis', 'Carlos', 'Diego', 'Jorge', 'Miguel', 'José', 'Emiliano', 'Santiago',
             'Rodrigo', 'Alejandro', 'Ricardo', 'Fernando', 'Javier', 'Andrés', 'Mateo', 'Héctor']
APELLIDOS = ['García', 'Martínez', 'López', 'González', 'Rodríguez', 'Hernández', 'Pérez',
             'Sánchez', 'Ramírez', 'Torres', 'Flores', 'Rivera', 'Gómez', 'Díaz', 'Cruz',
             'Morales', 'Reyes', 'Garza', 'Treviño', 'Cantú', 'Villarreal', 'Salinas']
CALLES = ['Av. Constitución', 'Av. Garza Sada', 'Calle Padre Mier', 'Av. Revolución',
          'Calle Hidalgo', 'Av. Lázaro Cárdenas', 'Calle Zaragoza', 'Av. Fundidora']
COLONIAS = ['Centro', 'Tecnológico', 'Del Valle', 'Cumbres', 'Mitras Centro', 'Contry', 'Obispado']

AREAS = [
  ('Psicología clínica', 'Evaluación y tratamiento de problemas emocionales y de conducta'),
  ('Terapia cognitivo-conductual', 'Intervención centrada en pensamientos y conductas'),
  ('Terapia familiar y de pareja', 'Trabajo con dinámicas familiares y de pareja'),
  ('Psicología de la salud', 'Adherencia a tratamientos y hábitos saludables'),
  ('Neuropsicología', 'Evaluación y rehabilitación de funciones cognitivas'),
  ('Psicología infantil y adolescente', 'Atención a niños, adolescentes y sus familias'),
  ('Terapia de aceptación y compromiso', 'Flexibilidad psicológica y acción basada en valores'),
  ('Psicología del trabajo', 'Estrés laboral, desgaste y conflictos en el trabajo'),
  ('Tanatología', 'Acompañamiento en procesos de duelo y pérdida'),
  ('Terapia breve', 'Intervenciones focalizadas de pocas sesiones'),
]

ROLES = [
  ('administrador', 'Acceso total: usuarios, terapeutas, consultas y bitácora'),
  ('recepcion', 'Registra pacientes, abre y cierra casos y maneja la agenda'),
  ('terapeuta', 'Atiende solo a sus pacientes asignados: expediente, planes y sesiones'),
  ('auditor', 'Solo lectura de la bitácora y de los indicadores agregados'),
]

TIPOS_ACTIVIDAD = [
  ('Psicoeducación', 'Explicación de conceptos sobre el problema y el tratamiento'),
  ('Reestructuración cognitiva', 'Identificar y cuestionar pensamientos automáticos'),
  ('Entrenamiento en respiración', 'Respiración diafragmática y control de la activación'),
  ('Relajación muscular progresiva', 'Tensar y relajar grupos musculares'),
  ('Revisión de tareas', 'Revisión de los acuerdos de la sesión anterior'),
  ('Exposición gradual', 'Acercamiento progresivo a situaciones evitadas'),
  ('Activación conductual', 'Programación de actividades agradables o con sentido'),
  ('Solución de problemas', 'Definir el problema, generar opciones y elegir una'),
  ('Mindfulness', 'Ejercicios de atención plena'),
  ('Registro de emociones', 'Revisión del registro emocional de la semana'),
  ('Entrenamiento en habilidades sociales', 'Ensayo de conductas asertivas'),
  ('Aplicación de cuestionario', 'Aplicación de un instrumento simulado'),
]

OBSERVACIONES = ['Paciente participativo, buena disposición.', 'Refiere mejoría en el sueño.',
                 'Se observa ansiedad al hablar del trabajo.', 'Cumplió parcialmente las tareas.',
                 'Llegó tarde; sesión más corta.', 'Buen manejo de las técnicas de respiración.',
                 'Reporta una semana difícil en casa.', 'Mayor claridad sobre sus objetivos.']
PROXIMAS = ['Revisar registro de pensamientos', 'Practicar exposición gradual',
            'Aplicar cuestionario de seguimiento', 'Revisar avance de objetivos',
            'Trabajar habilidades sociales', 'Continuar con activación conductual']

MOTIVOS = ['Ansiedad en el trabajo', 'Duelo reciente', 'Problemas de sueño', 'Estrés académico',
           'Conflictos familiares', 'Baja motivación', 'Manejo del enojo', 'Adaptación a un cambio de ciudad',
           'Seguimiento de hábitos de salud', 'Dificultades de concentración']

ENFOQUES = ['TCC', 'ACT', 'Sistémico', 'Humanista', 'Breve centrado en soluciones']

# (descripcion, indicador, inicial, meta)  -> algunas metas bajan y otras suben
OBJETIVOS = [
  ('Reducir síntomas de ánimo bajo', 'Puntuación ESC-ANIMO-SIM', 18, 8),
  ('Reducir síntomas de ansiedad', 'Puntuación ESC-ANSIEDAD-SIM', 16, 6),
  ('Mejorar adherencia a tareas terapéuticas', '% de tareas cumplidas', 30, 80),
  ('Mejorar hábitos de sueño', 'Horas de sueño por noche', 5, 7),
  ('Reducir conductas de evitación', 'Episodios de evitación por semana', 6, 1),
  ('Aumentar participación en actividades sociales', 'Actividades sociales por semana', 0, 3),
  ('Desarrollar habilidades de regulación emocional', 'Técnicas aplicadas por semana', 0, 5),
]


def q(valor):
  # Convierte un valor de Python a literal SQL
  if valor is None:
    return 'NULL'
  if isinstance(valor, bool):
    return 'true' if valor else 'false'
  if isinstance(valor, (int, float)):
    return str(valor)
  return "'" + str(valor).replace("'", "''") + "'"


def fila(valores):
  return '(' + ', '.join(q(v) for v in valores) + ')'


def fecha_aleatoria(inicio, fin):
  return inicio + timedelta(days=random.randint(0, (fin - inicio).days))


def telefono():
  return '81' + ''.join(str(random.randint(0, 9)) for _ in range(8))


def sin_acentos(texto):
  return (texto.lower().replace('á', 'a').replace('é', 'e').replace('í', 'i')
          .replace('ó', 'o').replace('ú', 'u').replace('ñ', 'n').replace(' ', ''))


sql = []
sql.append('-- =====================================================================')
sql.append('-- 03_datos.sql  (GENERADO por generar_datos.py, no editar a mano)')
sql.append('-- Datos ficticios. Cargar en una base recién creada:')
sql.append('--     psql -U terapia_user -d terapia -f 03_datos.sql')
sql.append('-- =====================================================================')
sql.append('BEGIN;')
sql.append('')

# --- Catálogos de texto para la pantalla -------------------------------
ETIQUETAS = [
  ('activo', 'Activo'), ('inactivo', 'Inactivo'), ('alta', 'Alta'),
  ('activa', 'Activo'), ('suspendida', 'Suspendido'), ('finalizada', 'Cerrado'),
  ('vigente', 'Vigente'), ('en_revision', 'En revisión'), ('cerrado', 'Cerrado'),
  ('pendiente', 'Pendiente'), ('en_progreso', 'En progreso'), ('logrado', 'Logrado'), ('descartado', 'Descartado'),
  ('cumplido', 'Cumplido'), ('cancelado', 'Cancelado'),
  ('programada', 'Programada'), ('confirmada', 'Confirmada'), ('en_curso', 'En curso'),
  ('cerrada', 'Cerrada'), ('cancelada', 'Cancelada'), ('no_asistio', 'No asistió'),
  ('presencial', 'Presencial'), ('videollamada', 'Videollamada'), ('telefonica', 'Telefónica'),
  ('M', 'Masculino'), ('F', 'Femenino'), ('O', 'Otro'), ('NO_ESPECIFICADO', 'No especificado'),
]
DIAS = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo']
MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio',
         'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
sql.append('INSERT INTO etiquetas (valor, texto) VALUES')
sql.append(',\n'.join(fila(e) for e in ETIQUETAS) + ';')
sql.append('')
sql.append('INSERT INTO dias_semana (numero, nombre) VALUES')
sql.append(',\n'.join(fila((i + 1, d)) for i, d in enumerate(DIAS)) + ';')
sql.append('')
sql.append('INSERT INTO meses (numero, nombre) VALUES')
sql.append(',\n'.join(fila((i + 1, m)) for i, m in enumerate(MESES)) + ';')
sql.append('')

sql.append("INSERT INTO modalidades (codigo, nombre) VALUES")
sql.append("('presencial', 'Presencial'), ('videollamada', 'Videollamada'), ('telefonica', 'Telefónica');")
sql.append('')
sql.append("INSERT INTO estados_sesion (codigo, nombre, permite_cambios) VALUES")
sql.append("('programada', 'Programada', true), ('confirmada', 'Confirmada', true), ('en_curso', 'En curso', true),")
sql.append("('cerrada', 'Cerrada', false), ('cancelada', 'Cancelada', true), ('no_asistio', 'No asistió', true);")
sql.append('')

# --- Áreas, roles y tipos de actividad ----------------------------------
sql.append('INSERT INTO areas (nombre, descripcion) VALUES')
sql.append(',\n'.join(fila(a) for a in AREAS) + ';')
sql.append('')
sql.append('INSERT INTO roles (nombre, descripcion) VALUES')
sql.append(',\n'.join(fila(r) for r in ROLES) + ';')
sql.append('')
sql.append('INSERT INTO tipos_actividad (nombre, descripcion) VALUES')
sql.append(',\n'.join(fila(t) for t in TIPOS_ACTIVIDAD) + ';')
sql.append('')

# --- Terapeutas --------------------------------------------------------
# 12 terapeutas: del 1 al 9 llevan casos, el 10 y el 11 están activos sin
# pacientes (se ven en el RIGHT JOIN y el FULL JOIN) y el 12 está inactivo.
N_TERAPEUTAS = 12
terapeutas = []
for i in range(N_TERAPEUTAS):
  genero = random.choice(['F', 'M'])
  nombre = random.choice(NOMBRES_F if genero == 'F' else NOMBRES_M)
  apellidos = random.choice(APELLIDOS) + ' ' + random.choice(APELLIDOS)
  correo = sin_acentos(nombre) + '.' + sin_acentos(apellidos.split()[0]) + str(i + 1) + '@terapia.mx'
  terapeutas.append((nombre, apellidos, 'CED-' + str(random.randint(1000000, 9999999)), correo,
                     telefono(), (i % len(AREAS)) + 1, 'inactivo' if i == N_TERAPEUTAS - 1 else 'activo'))
sql.append('INSERT INTO terapeutas (nombres, apellidos, cedula_profesional, email, telefono, id_area, estado) VALUES')
sql.append(',\n'.join(fila(t) for t in terapeutas) + ';')
sql.append('')

# --- Pacientes ---------------------------------------------------------
N_PACIENTES = 40
pacientes = []
registro_paciente = {}
for i in range(1, N_PACIENTES + 1):
  genero = random.choices(['F', 'M', 'O', 'NO_ESPECIFICADO', None], [46, 44, 4, 3, 3])[0]
  lista = NOMBRES_F if genero == 'F' else NOMBRES_M if genero == 'M' else NOMBRES_F + NOMBRES_M
  nombre = random.choice(lista)
  apellidos = random.choice(APELLIDOS) + ' ' + random.choice(APELLIDOS)
  nacimiento = fecha_aleatoria(date(1962, 1, 1), date(2007, 12, 31))
  registro = fecha_aleatoria(date(2025, 9, 1), date(2026, 9, 15)) if i <= 34 else fecha_aleatoria(date(2026, 10, 1), HOY)
  registro_paciente[i] = registro
  correo = sin_acentos(nombre) + '.' + sin_acentos(apellidos.split()[0]) + str(i) + '@correo.mx' if random.random() < 0.85 else None
  direccion = random.choice(CALLES) + ' ' + str(random.randint(100, 3999)) + ', Col. ' + random.choice(COLONIAS) + ', Monterrey'
  contacto = random.choice(NOMBRES_F + NOMBRES_M) + ' ' + random.choice(APELLIDOS)
  pacientes.append((nombre, apellidos, nacimiento.isoformat(), genero, correo, telefono(), direccion,
                    contacto, telefono(), 'activo', registro.isoformat() + ' 10:00:00'))
sql.append('INSERT INTO pacientes (nombres, apellidos, fecha_nacimiento, genero, email, telefono, direccion,')
sql.append('                       contacto_emergencia, telefono_emergencia, estado, fecha_registro) VALUES')
sql.append(',\n'.join(fila(p) for p in pacientes) + ';')
sql.append('')

# --- Consentimientos (uno por paciente) -------------------------------
consent = [(i, 'v1', True, random.random() < 0.75, registro_paciente[i].isoformat() + ' 10:05:00')
           for i in range(1, N_PACIENTES + 1)]
sql.append('INSERT INTO consentimientos (id_paciente, version_aviso, acepta_tratamiento, acepta_uso_anonimizado, fecha_aceptacion) VALUES')
sql.append(',\n'.join(fila(c) for c in consent) + ';')
sql.append('')

# --- Asignaciones ------------------------------------------------------
# Pacientes 1-34 tienen asignación. Los pacientes 31-34 terminaron (finalizada)
# y el 31 y 32 se reasignaron a otro terapeuta. Del 35 al 40 esperan asignación.
activos = [1, 2, 3, 4, 5, 6, 7, 8, 9]   # ids de terapeutas que llevan casos
asignaciones = []                  # (id_paciente, id_terapeuta, inicio, fin, motivo, estado)
for i in range(1, 35):
  inicio = registro_paciente[i] + timedelta(days=random.randint(1, 10))
  motivo = random.choice(MOTIVOS)
  if i >= 31:
    fin = inicio + timedelta(days=random.randint(60, 120))
    if fin > HOY - timedelta(days=20):
      fin = HOY - timedelta(days=20)
    asignaciones.append((i, random.choice(activos + [N_TERAPEUTAS]), inicio, fin, motivo, 'finalizada'))
  else:
    asignaciones.append((i, random.choice(activos), inicio, None, motivo, 'activa'))
for i in (31, 32):
  previa = [a for a in asignaciones if a[0] == i][0]
  nuevo = random.choice([t for t in activos if t != previa[1]])
  asignaciones.append((i, nuevo, previa[3] + timedelta(days=1), None, 'Continuidad con otro terapeuta', 'activa'))

sql.append('INSERT INTO asignaciones (id_paciente, id_terapeuta, fecha_inicio, fecha_fin, motivo, estado) VALUES')
sql.append(',\n'.join(fila((a[0], a[1], a[2].isoformat(), a[3].isoformat() if a[3] else None, a[4], a[5]))
                      for a in asignaciones) + ';')
sql.append('')

# --- Sesiones ----------------------------------------------------------
sesiones = []
for id_asig, a in enumerate(asignaciones, start=1):
  fin = a[3] or HOY
  # Algunas asignaciones activas dejaron de tener sesiones (pendiente: sin sesión reciente)
  if a[5] == 'activa' and random.random() < 0.12:
    fin = HOY - timedelta(days=random.randint(35, 60))
  fecha = datetime.combine(a[2] + timedelta(days=random.randint(1, 5)), datetime.min.time()).replace(hour=random.choice([9, 10, 11, 12, 16, 17, 18]))
  numero = 0
  while fecha.date() <= fin:
    numero += 1
    estado = random.choices(['cerrada', 'no_asistio', 'cancelada'], [80, 12, 8])[0]
    # Solo algunas sesiones recientes quedaron sin cerrar (pendiente: sesión sin cerrar)
    if a[5] == 'activa' and HOY - timedelta(days=30) <= fecha.date() < HOY - timedelta(days=1) and random.random() < 0.15:
      estado = 'programada'
    obs = random.choice(OBSERVACIONES) if estado == 'cerrada' else None
    prox = random.choice(PROXIMAS) if estado == 'cerrada' else None
    sesiones.append((id_asig, numero, fecha.isoformat(sep=' '), random.choice([50, 50, 50, 45, 60]),
                     random.choices(['presencial', 'videollamada', 'telefonica'], [60, 35, 5])[0],
                     'Seguimiento semanal' if numero > 1 else 'Primera sesión', obs, prox, estado))
    fecha += timedelta(days=random.choice([7, 7, 7, 14]))
  # Próxima sesión en el futuro para las asignaciones activas que siguen en curso
  if a[5] == 'activa' and fin == HOY:
    numero += 1
    futura = datetime.combine(HOY + timedelta(days=random.randint(1, 10)), datetime.min.time()).replace(hour=random.choice([9, 11, 16, 18]))
    sesiones.append((id_asig, numero, futura.isoformat(sep=' '), 50, 'presencial', 'Seguimiento semanal',
                     None, None, random.choice(['programada', 'confirmada'])))

sql.append('INSERT INTO sesiones (id_asignacion, numero_sesion, fecha_hora, duracion_min, modalidad, motivo,')
sql.append('                      observaciones, proxima_accion, estado) VALUES')
sql.append(',\n'.join(fila(s) for s in sesiones) + ';')
sql.append('')

# --- Actividades de las sesiones cerradas (1 o 2 por sesión) ------------
actividades = []
for id_ses, s in enumerate(sesiones, start=1):
  if s[8] == 'cerrada':
    for tipo in random.sample(range(1, len(TIPOS_ACTIVIDAD) + 1), random.randint(1, 2)):
      actividades.append((id_ses, tipo, None, random.choice([10, 15, 20, 25])))
sql.append('INSERT INTO actividades_sesion (id_sesion, id_tipo_actividad, descripcion, duracion_min) VALUES')
sql.append(',\n'.join(fila(x) for x in actividades) + ';')
sql.append('')

# --- Planes, objetivos y avances --------------------------------------
planes = []
objetivos = []
avances = []
for id_asig, a in enumerate(asignaciones, start=1):
  if a[5] == 'activa' and id_asig % 9 == 0:
    continue      # algunas asignaciones activas todavía no tienen plan (pendiente)
  inicio = a[2] + timedelta(days=14)
  if inicio > HOY:
    inicio = HOY
  revision = inicio + timedelta(days=random.choice([60, 90, 120]))
  if a[5] == 'activa':
    revision = HOY + timedelta(days=random.randint(10, 90))   # los planes vigentes se han ido revisando
  if a[5] == 'activa' and id_asig % 7 == 0:
    revision = HOY - timedelta(days=random.randint(5, 30))   # plan con revisión vencida
  if revision < inicio:
    inicio = revision - timedelta(days=60)
  estado = 'cerrado' if a[5] == 'finalizada' else 'vigente'
  planes.append((id_asig, 'Atender: ' + a[4].lower(), random.choice(ENFOQUES), inicio.isoformat(), revision.isoformat(), estado))
  id_plan = len(planes)
  for o in random.sample(OBJETIVOS, random.randint(2, 3)):
    descripcion, indicador, inicial, meta = o
    pasos = random.randint(0, 4)
    valor = inicial
    fecha_av = datetime.combine(inicio, datetime.min.time()).replace(hour=12)
    ultima = None
    for _ in range(pasos):
      fecha_av += timedelta(days=random.randint(10, 25))
      if fecha_av.date() > HOY:
        break
      valor = round(valor + (meta - inicial) * random.uniform(0.05, 0.35), 1)
      avances.append((len(objetivos) + 1, fecha_av.isoformat(sep=' '), valor))
      ultima = fecha_av.isoformat(sep=' ')
    avance = (valor - inicial) / (meta - inicial)
    if ultima is None:
      est, actual = 'pendiente', None
    elif avance >= 1:
      est, actual = 'logrado', valor
    else:
      est, actual = 'en_progreso', valor
    # Los objetivos de planes vigentes vencen en el futuro, salvo ~10 % (pendiente: objetivo vencido)
    fecha_obj = inicio + timedelta(days=120)
    if estado == 'vigente' and random.random() > 0.10:
      fecha_obj = HOY + timedelta(days=random.randint(15, 120))
    objetivos.append((id_plan, descripcion, indicador, inicial, meta, actual,
                      fecha_obj.isoformat(), est, ultima))

sql.append('INSERT INTO planes_terapeuticos (id_asignacion, objetivo_general, enfoque, fecha_inicio, fecha_revision, estado) VALUES')
sql.append(',\n'.join(fila(p) for p in planes) + ';')
sql.append('')
sql.append('INSERT INTO objetivos (id_plan, descripcion, indicador, valor_inicial, valor_meta, valor_actual,')
sql.append('                       fecha_objetivo, estado, fecha_actualizacion) VALUES')
sql.append(',\n'.join(fila(o) for o in objetivos) + ';')
sql.append('')
sql.append('INSERT INTO avances_objetivo (id_objetivo, fecha, valor_observado) VALUES')
sql.append(',\n'.join(fila(v) for v in avances) + ';')
sql.append('')

# --- Acuerdos ----------------------------------------------------------
# Las últimas sesiones cerradas de las asignaciones activas dejan 1 acuerdo.
TAREAS = ['Registrar pensamientos automáticos tres veces por semana', 'Caminar 20 minutos diarios',
          'Practicar respiración diafragmática antes de dormir', 'Llamar a un amigo esta semana',
          'Mantener horario fijo para dormir', 'Completar hoja de actividades agradables',
          'Leer el material de psicoeducación', 'Anotar situaciones que generan evitación']
acuerdos = []
for id_ses, s in enumerate(sesiones, start=1):
  a = asignaciones[s[0] - 1]
  fecha_s = datetime.fromisoformat(s[2]).date()
  if a[5] == 'activa' and s[8] == 'cerrada' and fecha_s >= HOY - timedelta(days=45) and random.random() < 0.5:
    limite = fecha_s + timedelta(days=7)
    if limite >= HOY:
      est = 'pendiente'
    else:
      est = random.choices(['cumplido', 'pendiente', 'cancelado'], [70, 22, 8])[0]   # pendiente y vencido
    acuerdos.append((id_ses, random.choice(TAREAS), limite.isoformat(), est, s[2]))
sql.append('INSERT INTO acuerdos (id_sesion, descripcion, fecha_limite, estado, fecha_registro) VALUES')
sql.append(',\n'.join(fila(x) for x in acuerdos) + ';')
sql.append('')

# --- Usuarios -----------------------------------------------------------
# password_hash = '!' no corresponde a ninguna contraseña: nadie puede entrar
# hasta correr fijar_contrasenas.py. Roles: 1 administrador, 2 recepcion,
# 3 terapeuta, 4 auditor. Cada terapeuta tiene su usuario (el 12 inactivo).
usuarios = [('admin', '!', 'Administración ALMA', 'admin@terapia.mx', 1, None, True),
            ('recepcion', '!', 'Recepción ALMA', 'recepcion@terapia.mx', 2, None, True),
            ('auditor', '!', 'Auditoría ALMA', 'auditoria@terapia.mx', 4, None, True)]
for i, t in enumerate(terapeutas, start=1):
  usuario = sin_acentos(t[0])[0] + sin_acentos(t[1].split()[0]) + str(i)
  usuarios.append((usuario, '!', t[0] + ' ' + t[1], None, 3, i, t[6] == 'activo'))
sql.append('INSERT INTO usuarios (nombre_usuario, password_hash, nombre_completo, email, id_rol, id_terapeuta, activo) VALUES')
sql.append(',\n'.join(fila(u) for u in usuarios) + ';')
sql.append('')

# La secuencia del código ya avanzó con los 40 pacientes por el DEFAULT,
# así que el siguiente paciente que se registre desde la app será PAC-2026-000041.
sql.append('COMMIT;')

with open('03_datos.sql', 'w', encoding='utf-8') as f:
  f.write('\n'.join(sql) + '\n')

print('03_datos.sql generado:',
      len(terapeutas), 'terapeutas,', len(pacientes), 'pacientes,', len(asignaciones), 'asignaciones,',
      len(sesiones), 'sesiones,', len(actividades), 'actividades,', len(planes), 'planes,', len(objetivos), 'objetivos,',
      len(avances), 'avances,', len(acuerdos), 'acuerdos,', len(usuarios), 'usuarios')
print('Usuarios:', ', '.join(u[0] for u in usuarios))
