
-- =====================================================================
-- Vistas que lee la aplicacion.
-- Todo lo que solo se muestra sale de una vista; todo lo que modifica datos
-- pasa por un stored procedure (04_procedimientos.sql).
-- Flask las lee con SELECT ... FROM v_... WHERE ..., y para filtrar por terapeuta
-- o por estado usa  columna = COALESCE(%s, columna):  si el valor es NULL la
-- condicion queda columna = columna, que es verdadera, y no filtra nada.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Usuarios y bitacora
-- ---------------------------------------------------------------------
CREATE VIEW v_usuarios AS
  SELECT u.id_usuario, u.usuario,
         r.nombre AS rol,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         u.activo,
         to_char(u.ultimo_acceso, 'DD/MM/YYYY HH24:MI') AS ultimo_acceso,
         u.contrasena_hash <> '!' AS tiene_contrasena
  FROM usuarios u
  INNER JOIN roles r     ON r.id_rol = u.id_rol
  LEFT JOIN terapeutas t ON t.id_terapeuta = u.id_terapeuta
  ORDER BY r.id_rol, u.usuario;

CREATE VIEW v_bitacora AS
  SELECT b.id_bitacora,
         to_char(b.fecha, 'DD/MM/YYYY HH24:MI:SS') AS fecha,
         u.usuario, b.tabla,
         b.operacion, b.id_registro, b.detalle,
         lower(b.operacion) AS clase
  FROM bitacora b
  LEFT JOIN usuarios u ON u.id_usuario = b.id_usuario
  ORDER BY b.fecha DESC, b.id_bitacora DESC;


-- ---------------------------------------------------------------------
-- Pacientes y expediente
-- ---------------------------------------------------------------------

-- Encabezado y tarjetas del expediente: cada conteo es una subconsulta del paciente
CREATE VIEW v_resumen_paciente AS
  SELECT p.id_paciente, p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         EXTRACT(YEAR FROM AGE(CURRENT_DATE, p.fecha_nacimiento))::INTEGER AS edad,
         p.estado,
         (SELECT t.nombres || ' ' || t.apellidos
            FROM asignaciones a
            INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
           WHERE a.id_paciente = p.id_paciente AND a.estado = 'activa') AS terapeuta,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente) AS sesiones,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente AND s.estado = 'cerrada') AS asistidas,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente AND s.estado = 'no_asistio') AS faltas,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente AND s.estado = 'cancelada') AS canceladas,
         (SELECT to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente AND s.estado = 'cerrada') AS ultima_sesion,
         (SELECT to_char(MIN(s.fecha_hora), 'DD/MM HH24:MI') FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente
             AND s.fecha_hora > CURRENT_TIMESTAMP
             AND s.estado IN ('programada', 'confirmada')) AS proxima_sesion,
         fn_adherencia(p.id_paciente) AS adherencia,
         e.texto AS estado_texto,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente) - 10 AS sesiones_anteriores,
         (SELECT COUNT(*) FROM objetivos o
            INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
            INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
           WHERE a.id_paciente = p.id_paciente AND pl.estado = 'vigente') AS objetivos,
         (SELECT COUNT(*) FROM acuerdos ac
            INNER JOIN sesiones s     ON s.id_sesion = ac.id_sesion
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_paciente = p.id_paciente) AS acuerdos
  FROM pacientes p
  INNER JOIN estados_paciente e ON e.valor = p.estado;

-- Todas las sesiones de cada paciente, de la mas reciente a la mas antigua
CREATE VIEW v_sesiones_paciente AS
  SELECT s.id_sesion, s.numero_sesion,
         to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI') AS fecha,
         m.texto AS modalidad,
         s.estado,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         e.texto AS estado_texto,
         to_char(s.fecha_hora, 'DD/MM/YYYY') AS dia,
         a.id_paciente
  FROM sesiones s
  INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
  INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN modalidades m    ON m.valor = s.modalidad
  INNER JOIN estados_sesion e ON e.valor = s.estado
  ORDER BY s.fecha_hora DESC, s.id_sesion DESC;

-- Objetivos de los planes vigentes, con su porcentaje de avance
CREATE VIEW v_objetivos_paciente AS
  SELECT o.id_objetivo, o.descripcion,
         o.indicador,
         o.valor_inicial::FLOAT8 AS valor_inicial,
         o.valor_meta::FLOAT8 AS valor_meta,
         o.valor_actual::FLOAT8 AS valor_actual,
         fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual) AS avance,
         o.estado,
         to_char(o.fecha_objetivo, 'DD/MM/YYYY') AS fecha_objetivo,
         a.id_paciente, pl.id_asignacion
  FROM objetivos o
  INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
  INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
  WHERE pl.estado = 'vigente'
  ORDER BY o.id_objetivo;

CREATE VIEW v_acuerdos_paciente AS
  SELECT ac.id_acuerdo, ac.descripcion,
         s.numero_sesion,
         to_char(ac.fecha_limite, 'DD/MM/YYYY') AS fecha_limite,
         ac.estado,
         ac.estado = 'pendiente' AND ac.fecha_limite < CURRENT_DATE AS vencido,
         e.texto AS estado_texto,
         a.id_paciente
  FROM acuerdos ac
  INNER JOIN sesiones s        ON s.id_sesion = ac.id_sesion
  INNER JOIN asignaciones a    ON a.id_asignacion = s.id_asignacion
  INNER JOIN estados_acuerdo e ON e.valor = ac.estado
  ORDER BY ac.estado DESC, ac.fecha_limite, ac.id_acuerdo;

-- Pacientes activos que todavia no tienen un caso abierto
CREATE VIEW v_pacientes_sin_caso AS
  SELECT p.id_paciente, p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM pacientes p
  LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
  WHERE p.estado = 'activo'
    AND a.id_asignacion IS NULL
  ORDER BY p.id_paciente;


-- ---------------------------------------------------------------------
-- Terapeutas
-- ---------------------------------------------------------------------
CREATE VIEW v_terapeutas AS
  SELECT t.id_terapeuta, t.nombres,
         t.apellidos, t.cedula_profesional,
         t.email, t.telefono,
         ar.nombre AS area, t.estado,
         COUNT(a.id_asignacion) AS casos_activos,
         e.texto AS estado_texto,
         t.nombres || ' ' || t.apellidos AS nombre_completo
  FROM terapeutas t
  INNER JOIN areas ar             ON ar.id_area = t.id_area
  LEFT JOIN asignaciones a        ON a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa'
  INNER JOIN estados_terapeuta e  ON e.valor = t.estado
  GROUP BY t.id_terapeuta, ar.nombre, e.texto
  ORDER BY t.id_terapeuta;

-- Ficha de un terapeuta
CREATE VIEW v_terapeuta_ficha AS
  SELECT t.id_terapeuta, t.nombres,
         t.apellidos, t.cedula_profesional,
         t.email, t.telefono,
         t.id_area, ar.nombre AS area,
         t.estado, e.texto AS estado_texto,
         to_char(t.fecha_registro, 'DD/MM/YYYY') AS registro,
         (SELECT COUNT(*) FROM asignaciones a
           WHERE a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa') AS casos_activos,
         (SELECT COUNT(*) FROM sesiones s
            INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
           WHERE a.id_terapeuta = t.id_terapeuta AND s.estado = 'cerrada') AS sesiones_cerradas,
         u.usuario
  FROM terapeutas t
  INNER JOIN areas ar            ON ar.id_area = t.id_area
  INNER JOIN estados_terapeuta e ON e.valor = t.estado
  LEFT JOIN usuarios u           ON u.id_terapeuta = t.id_terapeuta;

-- Casos activos de cada terapeuta, para su ficha
CREATE VIEW v_casos_terapeuta AS
  SELECT p.id_paciente, p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         to_char(a.fecha_inicio, 'DD/MM/YYYY') AS desde,
         a.motivo,
         COUNT(s.id_sesion) AS sesiones_cerradas,
         to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') AS ultima_sesion,
         a.id_terapeuta
  FROM asignaciones a
  INNER JOIN pacientes p ON p.id_paciente = a.id_paciente
  LEFT JOIN sesiones s   ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  WHERE a.estado = 'activa'
  GROUP BY p.id_paciente, a.fecha_inicio, a.motivo, a.id_terapeuta
  ORDER BY a.fecha_inicio DESC;


-- ---------------------------------------------------------------------
-- Casos y planes
-- ---------------------------------------------------------------------

-- Todos los casos; la pagina de casos los separa por estado y los formularios
-- toman solo los activos (y los que no tienen plan vigente)
CREATE VIEW v_casos AS
  SELECT a.id_asignacion, p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         to_char(a.fecha_inicio, 'DD/MM/YYYY') AS inicio,
         to_char(a.fecha_fin, 'DD/MM/YYYY') AS fin,
         a.motivo, a.estado,
         p.id_paciente, e.texto AS estado_texto,
         a.id_terapeuta,
         EXISTS (SELECT 1 FROM planes_terapeuticos pl
                  WHERE pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente') AS tiene_plan
  FROM asignaciones a
  INNER JOIN pacientes p          ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t         ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN estados_asignacion e ON e.valor = a.estado
  ORDER BY a.estado, a.fecha_inicio DESC, a.id_asignacion;

CREATE VIEW v_planes AS
  SELECT pl.id_plan, p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         pl.objetivo_general, pl.enfoque,
         pl.fecha_inicio,
         to_char(pl.fecha_revision, 'DD/MM/YYYY') AS revision,
         pl.estado,
         COUNT(o.id_objetivo) AS objetivos,
         p.id_paciente, e.texto AS estado_texto,
         pl.estado = 'vigente' AND pl.fecha_revision < CURRENT_DATE AS revision_vencida,
         a.id_terapeuta
  FROM planes_terapeuticos pl
  INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN estados_plan e ON e.valor = pl.estado
  LEFT JOIN objetivos o     ON o.id_plan = pl.id_plan
  GROUP BY pl.id_plan, p.codigo_paciente, p.nombres, p.apellidos,
           t.nombres, t.apellidos, p.id_paciente, e.texto, a.id_terapeuta
  ORDER BY pl.estado DESC, pl.fecha_revision, pl.id_plan;


-- ---------------------------------------------------------------------
-- Agenda y sesiones
-- ---------------------------------------------------------------------

-- Todas las sesiones con lo que necesitan la agenda y la pagina de inicio.
-- periodo: 'proxima' (de hoy en adelante), 'pasada' (ultimos 14 dias) o 'anterior'
CREATE VIEW v_agenda AS
  SELECT s.id_sesion,
         to_char(s.fecha_hora, 'HH24:MI') AS hora,
         p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         s.numero_sesion,
         m.texto AS modalidad,
         s.estado,
         p.id_paciente,
         s.fecha_hora::DATE AS fecha,
         e.texto AS estado_texto,
         s.fecha_hora <= CURRENT_TIMESTAMP + INTERVAL '30 minutes' AS ya_empezo,
         s.estado IN ('programada', 'confirmada', 'en_curso') AS por_atender,
         s.fecha_hora::DATE = CURRENT_DATE AS es_hoy,
         d.nombre AS dia,
         to_char(s.fecha_hora, 'DD/MM/YYYY') AS fecha_texto,
         d.nombre || ' ' || to_char(s.fecha_hora, 'DD/MM') AS dia_corto,
         CASE WHEN s.fecha_hora >= CURRENT_DATE      THEN 'proxima'
              WHEN s.fecha_hora >= CURRENT_DATE - 14 THEN 'pasada'
              ELSE 'anterior' END AS periodo,
         s.fecha_hora >= CURRENT_DATE AND s.fecha_hora < CURRENT_DATE + 7 AS esta_semana,
         a.id_terapeuta
  FROM sesiones s
  INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN modalidades m    ON m.valor = s.modalidad
  INNER JOIN estados_sesion e ON e.valor = s.estado
  INNER JOIN dias_semana d    ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
  ORDER BY s.fecha_hora, s.id_sesion;

-- Detalle de una sesion
CREATE VIEW v_sesion AS
  SELECT s.id_sesion, s.numero_sesion,
         to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI') AS fecha,
         to_char(s.fecha_hora, 'YYYY-MM-DD"T"HH24:MI') AS fecha_formulario,
         s.duracion_min, s.modalidad, m.texto AS modalidad_texto,
         s.motivo, s.observaciones, s.proxima_accion,
         s.estado, e.texto AS estado_texto, s.estado <> 'cerrada' AS editable,
         p.id_paciente, p.nombres || ' ' || p.apellidos AS paciente, p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta, a.id_terapeuta,
         s.id_asignacion
  FROM sesiones s
  INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN modalidades m    ON m.valor = s.modalidad
  INNER JOIN estados_sesion e ON e.valor = s.estado;

CREATE VIEW v_historial_sesion AS
  SELECT to_char(h.fecha, 'DD/MM/YYYY HH24:MI') AS fecha,
         ea.texto AS anterior, en.texto AS nuevo,
         u.usuario, h.id_sesion
  FROM historial_estados_sesion h
  INNER JOIN estados_sesion ea ON ea.valor = h.estado_anterior
  INNER JOIN estados_sesion en ON en.valor = h.estado_nuevo
  LEFT JOIN usuarios u         ON u.id_usuario = h.id_usuario
  ORDER BY h.fecha DESC, h.id_historial DESC;

CREATE VIEW v_actividades_sesion AS
  SELECT ac.id_actividad, ac.descripcion,
         o.descripcion AS objetivo,
         ac.id_sesion
  FROM actividades_sesion ac
  LEFT JOIN objetivos o ON o.id_objetivo = ac.id_objetivo
  ORDER BY ac.id_actividad;


-- ---------------------------------------------------------------------
-- Pendientes de la pagina de inicio: una vista por tipo.
-- sp_resumeninicio las cuenta y Flask lee cada una para la lista.
-- ---------------------------------------------------------------------
CREATE VIEW v_pend_sesiones AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Sesión ' || s.numero_sesion || ' (' || e.texto || ')' AS detalle,
         to_char(s.fecha_hora, 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         s.id_sesion, t.id_terapeuta,
         s.fecha_hora::DATE AS fecha
  FROM sesiones s
  INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN estados_sesion e ON e.valor = s.estado
  WHERE a.estado = 'activa'
    AND s.fecha_hora < CURRENT_DATE
    AND s.estado IN ('programada', 'confirmada', 'en_curso')
  ORDER BY fecha, p.id_paciente, detalle;

CREATE VIEW v_pend_sinsesion AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         CURRENT_DATE - MAX(s.fecha_hora)::DATE AS dias,
         to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta,
         MAX(s.fecha_hora)::DATE AS fecha
  FROM asignaciones a
  INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN sesiones s    ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 30
  GROUP BY p.codigo_paciente, t.nombres, t.apellidos, p.id_paciente, p.nombres, p.apellidos, t.id_terapeuta
  HAVING MAX(s.fecha_hora) IS NULL OR MAX(s.fecha_hora) < CURRENT_DATE - 30
  ORDER BY fecha, p.id_paciente;

CREATE VIEW v_pend_acuerdos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         ac.descripcion AS detalle,
         to_char(ac.fecha_limite, 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta,
         ac.fecha_limite AS fecha
  FROM acuerdos ac
  INNER JOIN sesiones s     ON s.id_sesion = ac.id_sesion
  INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE a.estado = 'activa'
    AND ac.estado = 'pendiente'
    AND ac.fecha_limite < CURRENT_DATE
  ORDER BY fecha, p.id_paciente, detalle;

CREATE VIEW v_pend_sinplan AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Asignado desde ' || to_char(a.fecha_inicio, 'DD/MM/YYYY') AS detalle,
         to_char(a.fecha_inicio, 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta,
         a.fecha_inicio AS fecha
  FROM asignaciones a
  INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN planes_terapeuticos pl ON pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 14
    AND pl.id_plan IS NULL
  ORDER BY fecha, p.id_paciente, detalle;

CREATE VIEW v_pend_planes AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Revisión programada para ' || to_char(pl.fecha_revision, 'DD/MM/YYYY') AS detalle,
         to_char(pl.fecha_revision, 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta,
         pl.fecha_revision AS fecha
  FROM planes_terapeuticos pl
  INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND pl.fecha_revision < CURRENT_DATE
  ORDER BY fecha, p.id_paciente, detalle;

CREATE VIEW v_pend_objetivos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         o.descripcion || ' (' ||
           fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual) || ' %)' AS detalle,
         to_char(o.fecha_objetivo, 'DD/MM/YYYY') AS fecha_texto,
         p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta,
         o.fecha_objetivo AS fecha
  FROM objetivos o
  INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
  INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
  INNER JOIN pacientes p            ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t           ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND o.fecha_objetivo < CURRENT_DATE
    AND o.estado IN ('pendiente', 'en_progreso')
  ORDER BY fecha, p.id_paciente, detalle;


-- =====================================================================
-- Vistas de consulta: una por cada tecnica de SQL. Se ven en /consultas.
-- =====================================================================
-- =====================================================================

-- INNER JOIN de 5 tablas: cada sesion con su paciente, terapeuta y area
CREATE VIEW v_sesiones_detalle AS
  SELECT s.id_sesion,
         to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI') AS fecha,
         p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         ar.nombre AS area,
         s.numero_sesion, s.estado
  FROM sesiones s
  INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN areas ar       ON ar.id_area = t.id_area
  WHERE s.fecha_hora >= CURRENT_DATE - 7
    AND s.fecha_hora < CURRENT_DATE + 7
  ORDER BY s.fecha_hora;

-- LEFT JOIN: todos los pacientes, tengan o no un caso activo
-- (los que no tienen caso salen con el terapeuta vacio)
CREATE VIEW v_pacientes_caso AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         p.estado,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         to_char(a.fecha_inicio, 'DD/MM/YYYY') AS caso_desde
  FROM pacientes p
  LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
  LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  ORDER BY p.codigo_paciente;

-- RIGHT JOIN: carga de cada terapeuta, incluidos los que no tienen casos
CREATE VIEW v_carga_terapeutas AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         t.estado,
         COUNT(a.id_asignacion) AS casos_activos
  FROM asignaciones a
  RIGHT JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta AND a.estado = 'activa'
  GROUP BY t.id_terapeuta, t.nombres, t.apellidos, t.estado
  ORDER BY casos_activos DESC, terapeuta;

-- FULL OUTER JOIN: pacientes activos sin caso y terapeutas activos sin pacientes, en una sola lista.
-- Los pacientes (con su caso activo, si lo tienen) se unen con los terapeutas. Las filas sin
-- caso son las que no tienen pareja: el paciente sin terapeuta o el terapeuta sin paciente.
CREATE VIEW v_sin_pareja AS
  SELECT p.nombres || ' ' || p.apellidos AS paciente_sin_terapeuta,
         t.nombres || ' ' || t.apellidos AS terapeuta_sin_pacientes
  FROM pacientes p
  LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
  FULL OUTER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  WHERE a.id_asignacion IS NULL
    AND (p.estado = 'activo' OR t.estado = 'activo')
  ORDER BY p.apellidos, t.apellidos;

-- CROSS JOIN: cada terapeuta activo con cada mes del año en curso (hasta el mes actual),
-- para que los meses sin sesiones aparezcan con 0
CREATE VIEW v_sesiones_mes_terapeuta AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         m.nombre AS mes,
         COUNT(s.id_sesion) AS sesiones_cerradas
  FROM terapeutas t
  CROSS JOIN meses m
  LEFT JOIN asignaciones a  ON a.id_terapeuta = t.id_terapeuta
  LEFT JOIN sesiones s      ON s.id_asignacion = a.id_asignacion
                           AND s.estado = 'cerrada'
                           AND EXTRACT(MONTH FROM s.fecha_hora) = m.numero
                           AND EXTRACT(YEAR FROM s.fecha_hora) = EXTRACT(YEAR FROM CURRENT_DATE)
  WHERE t.estado = 'activo'
    AND m.numero <= EXTRACT(MONTH FROM CURRENT_DATE)
  GROUP BY t.id_terapeuta, t.nombres, t.apellidos, m.numero, m.nombre
  ORDER BY terapeuta, m.numero;

-- SELF JOIN: dias que pasan entre una sesion cerrada y la siguiente del mismo caso
CREATE VIEW v_intervalo_sesiones AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         COUNT(*) AS pares_de_sesiones,
         ROUND(AVG(s2.fecha_hora::DATE - s1.fecha_hora::DATE), 1) AS promedio_dias,
         MAX(s2.fecha_hora::DATE - s1.fecha_hora::DATE) AS maximo_dias
  FROM sesiones s1
  INNER JOIN sesiones s2    ON s2.id_asignacion = s1.id_asignacion
                           AND s2.numero_sesion = s1.numero_sesion + 1
  INNER JOIN asignaciones a ON a.id_asignacion = s1.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  WHERE s1.estado = 'cerrada'
    AND s2.estado = 'cerrada'
  GROUP BY p.id_paciente, p.codigo_paciente, p.nombres, p.apellidos
  ORDER BY promedio_dias DESC;

-- Agregaciones por area: COUNT, SUM, AVG, MIN y MAX
CREATE VIEW v_resumen_areas AS
  SELECT ar.nombre AS area,
         COUNT(DISTINCT t.id_terapeuta) AS terapeutas,
         COUNT(s.id_sesion) AS sesiones_cerradas,
         SUM(s.duracion_min) AS minutos_totales,
         ROUND(AVG(s.duracion_min), 1) AS duracion_promedio,
         to_char(MIN(s.fecha_hora), 'DD/MM/YYYY') AS primera_sesion,
         to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') AS ultima_sesion
  FROM areas ar
  LEFT JOIN terapeutas t   ON t.id_area = ar.id_area
  LEFT JOIN asignaciones a ON a.id_terapeuta = t.id_terapeuta
  LEFT JOIN sesiones s     ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  GROUP BY ar.id_area, ar.nombre
  ORDER BY sesiones_cerradas DESC;

-- Subconsulta: pacientes con mas sesiones cerradas que el promedio.
-- La subconsulta calcula el promedio: sesiones cerradas entre pacientes que tienen alguna.
CREATE VIEW v_pacientes_sobre_promedio AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         COUNT(s.id_sesion) AS sesiones_cerradas
  FROM pacientes p
  INNER JOIN asignaciones a ON a.id_paciente = p.id_paciente
  INNER JOIN sesiones s     ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  GROUP BY p.id_paciente, p.codigo_paciente, p.nombres, p.apellidos
  HAVING COUNT(s.id_sesion) > (SELECT COUNT(*) * 1.0 / COUNT(DISTINCT a2.id_paciente)
                                 FROM sesiones s2
                                 INNER JOIN asignaciones a2 ON a2.id_asignacion = s2.id_asignacion
                                WHERE s2.estado = 'cerrada')
  ORDER BY sesiones_cerradas DESC;

-- Subconsulta con NOT IN: terapeutas activos sin sesiones cerradas en el mes actual.
-- La subconsulta da la lista de terapeutas que si tuvieron sesiones este mes.
CREATE VIEW v_terapeutas_sin_sesiones_mes AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         ar.nombre AS area
  FROM terapeutas t
  INNER JOIN areas ar ON ar.id_area = t.id_area
  WHERE t.estado = 'activo'
    AND t.id_terapeuta NOT IN (SELECT a.id_terapeuta
                                 FROM sesiones s
                                 INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
                                WHERE s.estado = 'cerrada'
                                  AND EXTRACT(MONTH FROM s.fecha_hora) = EXTRACT(MONTH FROM CURRENT_DATE)
                                  AND EXTRACT(YEAR FROM s.fecha_hora) = EXTRACT(YEAR FROM CURRENT_DATE))
  ORDER BY terapeuta;

-- CTE: adherencia por terapeuta (asistidas entre programadas que ya pasaron).
-- Dos consultas con nombre que despues se unen como si fueran tablas.
CREATE VIEW v_adherencia_terapeuta AS
  WITH programadas AS (
      SELECT a.id_terapeuta, COUNT(*) AS total
        FROM sesiones s
        INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
       WHERE s.fecha_hora <= CURRENT_TIMESTAMP
         AND s.estado <> 'cancelada'
       GROUP BY a.id_terapeuta
  ),
  asistidas AS (
      SELECT a.id_terapeuta, COUNT(*) AS total
        FROM sesiones s
        INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
       WHERE s.estado = 'cerrada'
       GROUP BY a.id_terapeuta
  )
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         p.total AS programadas,
         x.total AS asistidas,
         ROUND(x.total * 100.0 / p.total, 1) AS adherencia_pct
  FROM programadas p
  INNER JOIN asistidas x  ON x.id_terapeuta = p.id_terapeuta
  INNER JOIN terapeutas t ON t.id_terapeuta = p.id_terapeuta
  ORDER BY adherencia_pct DESC;

-- Funciones de ventana: ranking de terapeutas por sesiones cerradas en los ultimos 90 dias
CREATE VIEW v_ranking_terapeutas AS
  WITH totales AS (
      SELECT t.id_terapeuta,
             t.nombres || ' ' || t.apellidos AS terapeuta,
             ar.nombre AS area,
             COUNT(s.id_sesion) AS sesiones
        FROM terapeutas t
        INNER JOIN areas ar      ON ar.id_area = t.id_area
        LEFT JOIN asignaciones a ON a.id_terapeuta = t.id_terapeuta
        LEFT JOIN sesiones s     ON s.id_asignacion = a.id_asignacion
                                AND s.estado = 'cerrada'
                                AND s.fecha_hora >= CURRENT_DATE - 90
       GROUP BY t.id_terapeuta, t.nombres, t.apellidos, ar.nombre
  )
  SELECT ROW_NUMBER() OVER (ORDER BY sesiones DESC, terapeuta) AS fila,
         RANK()       OVER (ORDER BY sesiones DESC) AS rank,
         DENSE_RANK() OVER (ORDER BY sesiones DESC) AS dense_rank,
         terapeuta, area, sesiones,
         SUM(sesiones) OVER () AS total_clinica
  FROM totales
  ORDER BY fila;

-- Funciones de ventana: evolucion de cada objetivo, medicion por medicion.
-- PARTITION BY separa los objetivos; ORDER BY recorre las mediciones por fecha.
CREATE VIEW v_evolucion_objetivos AS
  SELECT o.id_objetivo,
         o.descripcion AS objetivo,
         to_char(av.fecha, 'DD/MM/YYYY') AS fecha,
         av.valor_observado AS valor,
         LAG(av.valor_observado)  OVER (PARTITION BY av.id_objetivo ORDER BY av.fecha) AS anterior,
         LEAD(av.valor_observado) OVER (PARTITION BY av.id_objetivo ORDER BY av.fecha) AS siguiente,
         ROUND(AVG(av.valor_observado) OVER (PARTITION BY av.id_objetivo ORDER BY av.fecha), 2) AS promedio_acumulado
  FROM avances_objetivo av
  INNER JOIN objetivos o ON o.id_objetivo = av.id_objetivo
  ORDER BY o.id_objetivo, av.fecha;

-- Cada paciente con su ultima sesion cerrada
CREATE VIEW v_ultima_sesion_paciente AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') AS ultima_sesion,
         CURRENT_DATE - MAX(s.fecha_hora)::DATE AS dias_sin_sesion
  FROM pacientes p
  INNER JOIN asignaciones a ON a.id_paciente = p.id_paciente
  INNER JOIN sesiones s     ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  GROUP BY p.id_paciente, p.codigo_paciente, p.nombres, p.apellidos
  ORDER BY dias_sin_sesion DESC;
