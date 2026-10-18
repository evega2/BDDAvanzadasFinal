CREATE OR REPLACE PROCEDURE sp_obtenersesiones(
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_sesiones';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, s.fecha_hora,
             p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             s.numero_sesion, s.modalidad,
             s.estado, p.id_paciente,
             s.fecha_hora::DATE,
             s.fecha_hora >= CURRENT_DATE
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE s.fecha_hora >= CURRENT_DATE - 14
      ORDER BY s.fecha_hora;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_proximassesiones(
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_proximas';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, s.fecha_hora,
             p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             s.modalidad, s.estado,
             p.id_paciente
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE s.fecha_hora >= CURRENT_DATE
        AND s.fecha_hora < CURRENT_DATE + 7
        AND s.estado IN ('programada', 'confirmada', 'en_curso')
      ORDER BY s.fecha_hora;
END;
$$;

CREATE OR REPLACE PROCEDURE sp_resumeninicio(
   OUT p_resumen REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_resumen := 'cursor_inicio';

    OPEN p_resumen FOR
      SELECT
        (SELECT COUNT(*) FROM pacientes WHERE estado = 'activo'),
        (SELECT COUNT(*) FROM asignaciones WHERE estado = 'activa'),
        (SELECT COUNT(*) FROM sesiones
          WHERE fecha_hora::DATE = CURRENT_DATE
            AND estado IN ('programada', 'confirmada', 'en_curso')),
        (SELECT COUNT(*) FROM sesiones
          WHERE fecha_hora >= CURRENT_DATE AND fecha_hora < CURRENT_DATE + 7
            AND estado IN ('programada', 'confirmada', 'en_curso')),
        (SELECT ROUND(AVG(fn_adherencia(id_paciente)), 1) FROM asignaciones
          WHERE estado = 'activa'),
        (SELECT COUNT(*) FROM pacientes p
          WHERE p.estado = 'activo'
            AND NOT EXISTS (SELECT 1 FROM asignaciones a
                             WHERE a.id_paciente = p.id_paciente AND a.estado = 'activa'));
END;
$$;

CREATE OR REPLACE PROCEDURE sp_obtenerpendientes(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendientes';

    OPEN p_pendientes FOR
      SELECT 'Sesión sin cerrar' AS tipo, p.codigo_paciente,
             t.nombres || ' ' || t.apellidos AS terapeuta,
             'Sesión ' || s.numero_sesion || ' (' || s.estado || ')' AS detalle,
             s.fecha_hora::DATE AS fecha, p.id_paciente,
             p.nombres || ' ' || p.apellidos AS paciente
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
        AND s.fecha_hora < CURRENT_DATE
        AND s.estado IN ('programada', 'confirmada', 'en_curso')

      UNION ALL

      SELECT 'Sin sesión reciente', p.codigo_paciente,
             t.nombres || ' ' || t.apellidos,
             COALESCE('Última sesión cerrada hace ' ||
                      (CURRENT_DATE - MAX(s.fecha_hora)::DATE) || ' días',
                      'Ninguna sesión cerrada'),
             MAX(s.fecha_hora)::DATE, p.id_paciente,
             p.nombres || ' ' || p.apellidos
      FROM asignaciones a
      JOIN pacientes p     ON p.id_paciente = a.id_paciente
      JOIN terapeutas t    ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN sesiones s ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
      WHERE a.estado = 'activa'
        AND a.fecha_inicio < CURRENT_DATE - 30
      GROUP BY p.codigo_paciente, t.nombres, t.apellidos, p.id_paciente, p.nombres, p.apellidos
      HAVING MAX(s.fecha_hora) IS NULL OR MAX(s.fecha_hora) < CURRENT_DATE - 30

      UNION ALL

      SELECT 'Plan sin revisar', p.codigo_paciente,
             t.nombres || ' ' || t.apellidos,
             'Revisión programada para ' || to_char(pl.fecha_revision, 'DD/MM/YYYY'),
             pl.fecha_revision, p.id_paciente,
             p.nombres || ' ' || p.apellidos
      FROM planes_terapeuticos pl
      JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE pl.estado = 'vigente'
        AND pl.fecha_revision < CURRENT_DATE

      UNION ALL

      SELECT 'Sin plan terapéutico', p.codigo_paciente,
             t.nombres || ' ' || t.apellidos,
             'Asignado desde ' || to_char(a.fecha_inicio, 'DD/MM/YYYY'),
             a.fecha_inicio, p.id_paciente,
             p.nombres || ' ' || p.apellidos
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
        AND a.fecha_inicio < CURRENT_DATE - 14
        AND NOT EXISTS (SELECT 1 FROM planes_terapeuticos pl
                         WHERE pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente')

      UNION ALL

      SELECT 'Acuerdo vencido', p.codigo_paciente,
             t.nombres || ' ' || t.apellidos,
             ac.descripcion,
             ac.fecha_limite, p.id_paciente,
             p.nombres || ' ' || p.apellidos
      FROM acuerdos ac
      JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
        AND ac.estado = 'pendiente'
        AND ac.fecha_limite < CURRENT_DATE

      UNION ALL

      SELECT 'Objetivo vencido', p.codigo_paciente,
             t.nombres || ' ' || t.apellidos,
             o.descripcion || ' (' ||
               fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual) || ' %)',
             o.fecha_objetivo, p.id_paciente,
             p.nombres || ' ' || p.apellidos
      FROM objetivos o
      JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
      JOIN pacientes p            ON p.id_paciente = a.id_paciente
      JOIN terapeutas t           ON t.id_terapeuta = a.id_terapeuta
      WHERE pl.estado = 'vigente'
        AND o.fecha_objetivo < CURRENT_DATE
        AND o.estado IN ('pendiente', 'en_progreso')

      ORDER BY tipo, fecha;
END;
$$;
