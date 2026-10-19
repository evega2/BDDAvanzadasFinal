
-- =====================================================================
-- Vistas de consulta. Flask las lee con SELECT * FROM v_...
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
