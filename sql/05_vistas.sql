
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
CREATE VIEW v_pacientes_caso AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         p.estado,
         COALESCE(t.nombres || ' ' || t.apellidos, 'Sin terapeuta') AS terapeuta,
         to_char(a.fecha_inicio, 'DD/MM/YYYY') AS caso_desde
  FROM pacientes p
  LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
  LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  ORDER BY a.fecha_inicio NULLS FIRST, p.codigo_paciente;

-- RIGHT JOIN: carga de cada terapeuta, incluidos los que no tienen casos
CREATE VIEW v_carga_terapeutas AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         t.estado,
         COUNT(a.id_asignacion) AS casos_activos
  FROM asignaciones a
  RIGHT JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta AND a.estado = 'activa'
  GROUP BY t.id_terapeuta, t.nombres, t.apellidos, t.estado
  ORDER BY casos_activos DESC, terapeuta;

-- FULL OUTER JOIN: pacientes activos sin terapeuta y terapeutas activos sin pacientes, en una sola lista
CREATE VIEW v_sin_pareja AS
  SELECT COALESCE(x.paciente, '(ninguno)') AS paciente,
         COALESCE(y.terapeuta, '(ninguno)') AS terapeuta,
         CASE WHEN x.id_paciente IS NULL THEN 'Terapeuta sin pacientes'
              ELSE 'Paciente sin terapeuta' END AS situacion
  FROM (SELECT p.id_paciente, p.nombres || ' ' || p.apellidos AS paciente, a.id_terapeuta
          FROM pacientes p
          LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
         WHERE p.estado = 'activo') x
  FULL OUTER JOIN
       (SELECT t.id_terapeuta, t.nombres || ' ' || t.apellidos AS terapeuta
          FROM terapeutas t
         WHERE t.estado = 'activo') y
    ON y.id_terapeuta = x.id_terapeuta
  WHERE x.id_paciente IS NULL OR y.id_terapeuta IS NULL
  ORDER BY situacion, paciente, terapeuta;

-- CROSS JOIN: cada terapeuta activo con cada uno de los ultimos 3 meses,
-- para que los meses sin sesiones aparezcan con 0
CREATE VIEW v_sesiones_mes_terapeuta AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         m.nombre || ' ' || EXTRACT(YEAR FROM g.mes)::INTEGER AS mes,
         COUNT(s.id_sesion) AS sesiones_cerradas
  FROM terapeutas t
  CROSS JOIN generate_series(date_trunc('month', CURRENT_DATE) - INTERVAL '2 months',
                             date_trunc('month', CURRENT_DATE), INTERVAL '1 month') AS g(mes)
  INNER JOIN meses m        ON m.numero = EXTRACT(MONTH FROM g.mes)
  LEFT JOIN asignaciones a  ON a.id_terapeuta = t.id_terapeuta
  LEFT JOIN sesiones s      ON s.id_asignacion = a.id_asignacion
                           AND s.estado = 'cerrada'
                           AND date_trunc('month', s.fecha_hora) = g.mes
  WHERE t.estado = 'activo'
  GROUP BY t.id_terapeuta, t.nombres, t.apellidos, g.mes, m.nombre
  ORDER BY terapeuta, g.mes;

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
         COALESCE(SUM(s.duracion_min), 0) AS minutos_totales,
         ROUND(AVG(s.duracion_min), 1) AS duracion_promedio,
         to_char(MIN(s.fecha_hora), 'DD/MM/YYYY') AS primera_sesion,
         to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') AS ultima_sesion
  FROM areas ar
  LEFT JOIN terapeutas t   ON t.id_area = ar.id_area
  LEFT JOIN asignaciones a ON a.id_terapeuta = t.id_terapeuta
  LEFT JOIN sesiones s     ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  GROUP BY ar.id_area, ar.nombre
  ORDER BY sesiones_cerradas DESC;

-- Subconsulta: pacientes con mas sesiones cerradas que el promedio
CREATE VIEW v_pacientes_sobre_promedio AS
  SELECT p.codigo_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         COUNT(s.id_sesion) AS sesiones_cerradas,
         (SELECT ROUND(AVG(c.total), 1)
            FROM (SELECT COUNT(*) AS total
                    FROM sesiones s3
                    INNER JOIN asignaciones a3 ON a3.id_asignacion = s3.id_asignacion
                   WHERE s3.estado = 'cerrada'
                   GROUP BY a3.id_paciente) c) AS promedio
  FROM pacientes p
  INNER JOIN asignaciones a ON a.id_paciente = p.id_paciente
  INNER JOIN sesiones s     ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  GROUP BY p.id_paciente, p.codigo_paciente, p.nombres, p.apellidos
  HAVING COUNT(s.id_sesion) > (SELECT AVG(c.total)
                                 FROM (SELECT COUNT(*) AS total
                                         FROM sesiones s3
                                         INNER JOIN asignaciones a3 ON a3.id_asignacion = s3.id_asignacion
                                        WHERE s3.estado = 'cerrada'
                                        GROUP BY a3.id_paciente) c)
  ORDER BY sesiones_cerradas DESC;

-- Subconsulta con NOT EXISTS: terapeutas activos sin sesiones cerradas en el mes actual
CREATE VIEW v_terapeutas_sin_sesiones_mes AS
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         ar.nombre AS area,
         (SELECT COUNT(*) FROM asignaciones a
           WHERE a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa') AS casos_activos
  FROM terapeutas t
  INNER JOIN areas ar ON ar.id_area = t.id_area
  WHERE t.estado = 'activo'
    AND NOT EXISTS (SELECT 1
                      FROM sesiones s
                      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
                     WHERE a.id_terapeuta = t.id_terapeuta
                       AND s.estado = 'cerrada'
                       AND s.fecha_hora >= date_trunc('month', CURRENT_DATE))
  ORDER BY terapeuta;

-- CTE: adherencia por terapeuta (asistidas entre programadas que ya pasaron)
CREATE VIEW v_adherencia_terapeuta AS
  WITH pasadas AS (
      SELECT a.id_terapeuta, s.estado
        FROM sesiones s
        INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
       WHERE s.fecha_hora <= CURRENT_TIMESTAMP
         AND s.estado <> 'cancelada'
  ),
  conteo AS (
      SELECT id_terapeuta,
             COUNT(*) AS programadas,
             COUNT(*) FILTER (WHERE estado = 'cerrada') AS asistidas,
             COUNT(*) FILTER (WHERE estado = 'no_asistio') AS faltas
        FROM pasadas
       GROUP BY id_terapeuta
  )
  SELECT t.nombres || ' ' || t.apellidos AS terapeuta,
         c.programadas, c.asistidas, c.faltas,
         ROUND(c.asistidas * 100.0 / c.programadas, 1) AS adherencia_pct
  FROM conteo c
  INNER JOIN terapeutas t ON t.id_terapeuta = c.id_terapeuta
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
         SUM(sesiones) OVER () AS total_clinica,
         ROUND(sesiones * 100.0 / NULLIF(SUM(sesiones) OVER (), 0), 1) AS porcentaje
  FROM totales
  ORDER BY fila;

-- Funciones de ventana: evolucion de cada objetivo, medicion por medicion
CREATE VIEW v_evolucion_objetivos AS
  SELECT o.id_objetivo,
         o.descripcion AS objetivo,
         to_char(av.fecha, 'DD/MM/YYYY') AS fecha,
         av.valor_observado AS valor,
         LAG(av.valor_observado)  OVER w AS anterior,
         av.valor_observado - LAG(av.valor_observado) OVER w AS cambio,
         LEAD(av.valor_observado) OVER w AS siguiente,
         ROUND(AVG(av.valor_observado) OVER w, 2) AS promedio_acumulado,
         COUNT(*) OVER w AS medicion_num,
         SUM(av.valor_observado - o.valor_inicial) OVER w AS cambio_acumulado
  FROM avances_objetivo av
  INNER JOIN objetivos o ON o.id_objetivo = av.id_objetivo
  WINDOW w AS (PARTITION BY av.id_objetivo ORDER BY av.fecha, av.id_avance)
  ORDER BY o.id_objetivo, av.fecha, av.id_avance;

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
