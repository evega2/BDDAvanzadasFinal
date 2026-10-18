
CREATE OR REPLACE FUNCTION fn_edad(p_fecha DATE)
RETURNS INTEGER
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN EXTRACT(YEAR FROM AGE(CURRENT_DATE, p_fecha))::INTEGER;
END;
$$;

CREATE OR REPLACE FUNCTION fn_porcentaje_avance(
    p_inicial NUMERIC,
    p_meta    NUMERIC,
    p_actual  NUMERIC
)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_pct NUMERIC;
BEGIN
    IF p_actual IS NULL OR p_meta = p_inicial THEN
        RETURN 0;
    END IF;

    v_pct := (p_actual - p_inicial) / (p_meta - p_inicial) * 100;

    IF v_pct < 0 THEN
        v_pct := 0;
    ELSIF v_pct > 100 THEN
        v_pct := 100;
    END IF;

    RETURN ROUND(v_pct, 1);
END;
$$;

CREATE OR REPLACE FUNCTION fn_adherencia(p_id_paciente BIGINT)
RETURNS NUMERIC
LANGUAGE plpgsql
AS $$
DECLARE
    v_programadas INTEGER;
    v_asistidas   INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_programadas
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente
       AND s.fecha_hora <= CURRENT_TIMESTAMP
       AND s.estado <> 'cancelada';

    SELECT COUNT(*) INTO v_asistidas
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente
       AND s.estado = 'cerrada';

    IF v_programadas = 0 THEN
        RETURN NULL;
    END IF;

    RETURN ROUND(v_asistidas * 100.0 / v_programadas, 1);
END;
$$;

CREATE PROCEDURE sp_obtenerpacientes(
   OUT p_pacientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pacientes := 'cursor_pacientes';

    OPEN p_pacientes FOR
      SELECT p.id_paciente, p.codigo_paciente,
             p.nombres, p.apellidos,
             p.fecha_nacimiento, fn_edad(p.fecha_nacimiento),
             p.genero, p.telefono, p.estado,
             t.nombres || ' ' || t.apellidos,
             (SELECT COUNT(*) FROM asignaciones x WHERE x.id_paciente = p.id_paciente)
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      ORDER BY p.id_paciente;
END;
$$;

CREATE PROCEDURE sp_obtenerpaciente(
    IN p_id_paciente BIGINT,
    OUT p_paciente REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_paciente := 'cursor_paciente';

    OPEN p_paciente FOR
      SELECT id_paciente, nombres,
             apellidos, fecha_nacimiento,
             genero, email, telefono,
             direccion, contacto_emergencia,
             telefono_emergencia, estado,
             codigo_paciente
      FROM pacientes WHERE id_paciente = p_id_paciente;
END;
$$;

CREATE PROCEDURE sp_insertapaciente(
   IN p_nombres VARCHAR(100),
   IN p_apellidos VARCHAR(100),
   IN p_fecha DATE,
   IN p_genero VARCHAR(20),
   IN p_mail VARCHAR(150),
   IN p_tel VARCHAR(30),
   IN p_dir TEXT,
   IN p_contacto VARCHAR(150),
   IN p_tel_emergencia VARCHAR(30),
   IN p_acepta_anonimo BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_paciente BIGINT;
BEGIN
    INSERT INTO pacientes (nombres, apellidos, fecha_nacimiento, genero, email, telefono,
                           direccion, contacto_emergencia, telefono_emergencia)
    VALUES (p_nombres, p_apellidos, p_fecha, p_genero, p_mail, p_tel,
            p_dir, p_contacto, p_tel_emergencia)
    RETURNING id_paciente INTO v_id_paciente;

    INSERT INTO consentimientos (id_paciente, acepta_tratamiento, acepta_uso_anonimizado)
    VALUES (v_id_paciente, true, p_acepta_anonimo);
END;
$$;

CREATE PROCEDURE sp_actualizapaciente(
  IN p_id_paciente BIGINT,
  IN p_nombres VARCHAR(100),
  IN p_apellidos VARCHAR(100),
  IN p_fecha_nacimiento DATE,
  IN p_genero VARCHAR(20),
  IN p_email VARCHAR(150),
  IN p_telefono VARCHAR(30),
  IN p_direccion TEXT,
  IN p_contacto VARCHAR(150),
  IN p_tel_emergencia VARCHAR(30),
  IN p_estado VARCHAR(20)
)
LANGUAGE plpgsql
AS $$
  BEGIN
     UPDATE pacientes SET
          nombres = p_nombres,
          apellidos = p_apellidos,
          fecha_nacimiento = p_fecha_nacimiento,
          genero = p_genero,
          email = p_email,
          telefono = p_telefono,
          direccion = p_direccion,
          contacto_emergencia = p_contacto,
          telefono_emergencia = p_tel_emergencia,
          estado = p_estado
      WHERE id_paciente = p_id_paciente;
  END;
$$;

CREATE PROCEDURE sp_borrapaciente(
  IN p_id_paciente BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM asignaciones WHERE id_paciente = p_id_paciente) THEN
    RAISE NOTICE 'El paciente % tiene historial y no se puede borrar', p_id_paciente;
  ELSE
    DELETE FROM pacientes WHERE id_paciente = p_id_paciente;
  END IF;
END;
$$;

CREATE PROCEDURE sp_resumenpaciente(
    IN p_id_paciente BIGINT,
    OUT p_resumen REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_resumen := 'cursor_resumen';

    OPEN p_resumen FOR
      SELECT p.id_paciente, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             fn_edad(p.fecha_nacimiento), p.estado,
             (SELECT t.nombres || ' ' || t.apellidos
                FROM asignaciones a JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
               WHERE a.id_paciente = p.id_paciente AND a.estado = 'activa'),
             COUNT(s.id_sesion),
             SUM(CASE WHEN s.estado = 'cerrada' THEN 1 ELSE 0 END),
             SUM(CASE WHEN s.estado = 'no_asistio' THEN 1 ELSE 0 END),
             SUM(CASE WHEN s.estado = 'cancelada' THEN 1 ELSE 0 END),
             MAX(CASE WHEN s.estado = 'cerrada' THEN s.fecha_hora END),
             MIN(CASE WHEN s.fecha_hora > CURRENT_TIMESTAMP
                       AND s.estado IN ('programada', 'confirmada') THEN s.fecha_hora END),
             fn_adherencia(p.id_paciente)
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente
      LEFT JOIN sesiones s     ON s.id_asignacion = a.id_asignacion
      WHERE p.id_paciente = p_id_paciente
      GROUP BY p.id_paciente, p.codigo_paciente, p.nombres, p.apellidos,
               p.fecha_nacimiento, p.estado;
END;
$$;

CREATE PROCEDURE sp_sesionespaciente(
    IN p_id_paciente BIGINT,
    OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_sesionespaciente';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, s.numero_sesion,
             s.fecha_hora, s.modalidad,
             s.estado, t.nombres || ' ' || t.apellidos
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      WHERE a.id_paciente = p_id_paciente
      ORDER BY s.fecha_hora DESC;
END;
$$;

CREATE PROCEDURE sp_objetivospaciente(
    IN p_id_paciente BIGINT,
    OUT p_objetivos REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_objetivos := 'cursor_objetivos';

    OPEN p_objetivos FOR
      SELECT o.id_objetivo, o.descripcion,
             o.indicador, o.valor_inicial,
             o.valor_meta, o.valor_actual,
             fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual),
             o.estado, o.fecha_objetivo
      FROM objetivos o
      JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
      WHERE a.id_paciente = p_id_paciente
        AND pl.estado = 'vigente'
      ORDER BY o.id_objetivo;
END;
$$;

CREATE PROCEDURE sp_obtenerterapeutas(
   OUT p_terapeutas REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_terapeutas := 'cursor_terapeutas';

    OPEN p_terapeutas FOR
      SELECT t.id_terapeuta, t.nombres,
             t.apellidos, t.cedula_profesional,
             t.email, t.telefono,
             ar.nombre, t.estado,
             (SELECT COUNT(*) FROM asignaciones a
               WHERE a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa')
      FROM terapeutas t
      JOIN areas ar ON ar.id_area = t.id_area
      ORDER BY t.id_terapeuta;
END;
$$;

CREATE PROCEDURE sp_obtenerareas(
   OUT p_areas REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_areas := 'cursor_areas';

    OPEN p_areas FOR
      SELECT id_area, nombre
      FROM areas
      ORDER BY nombre;
END;
$$;

CREATE PROCEDURE sp_insertaterapeuta(
   IN p_nombres VARCHAR(100),
   IN p_apellidos VARCHAR(100),
   IN p_cedula VARCHAR(50),
   IN p_mail VARCHAR(150),
   IN p_tel VARCHAR(30),
   IN p_area BIGINT
)
LANGUAGE plpgsql
AS $$
 BEGIN
    INSERT INTO terapeutas (nombres, apellidos, cedula_profesional, email, telefono, id_area)
    VALUES (p_nombres, p_apellidos, p_cedula, p_mail, p_tel, p_area);
 END;
$$;

CREATE PROCEDURE sp_obtenerasignaciones(
   OUT p_asignaciones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_asignaciones := 'cursor_asignaciones';

    OPEN p_asignaciones FOR
      SELECT a.id_asignacion, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             a.fecha_inicio, a.fecha_fin,
             a.motivo, a.estado,
             p.id_paciente
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      ORDER BY a.estado, a.fecha_inicio DESC;
END;
$$;

CREATE PROCEDURE sp_pacientessinasignacion(
   OUT p_pacientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pacientes := 'cursor_sinasignacion';

    OPEN p_pacientes FOR
      SELECT p.id_paciente, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos
      FROM pacientes p
      WHERE p.estado = 'activo'
        AND NOT EXISTS (SELECT 1 FROM asignaciones a
                         WHERE a.id_paciente = p.id_paciente AND a.estado = 'activa')
      ORDER BY p.id_paciente;
END;
$$;

CREATE PROCEDURE sp_terapeutasactivos(
   OUT p_terapeutas REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_terapeutas := 'cursor_terapeutasactivos';

    OPEN p_terapeutas FOR
      SELECT t.id_terapeuta, t.nombres || ' ' || t.apellidos, ar.nombre
      FROM terapeutas t
      JOIN areas ar ON ar.id_area = t.id_area
      WHERE t.estado = 'activo'
      ORDER BY t.apellidos;
END;
$$;

CREATE PROCEDURE sp_insertaasignacion(
   IN p_id_paciente BIGINT,
   IN p_id_terapeuta BIGINT,
   IN p_motivo VARCHAR(200)
)
LANGUAGE plpgsql
AS $$
 BEGIN
    INSERT INTO asignaciones (id_paciente, id_terapeuta, motivo)
    VALUES (p_id_paciente, p_id_terapeuta, p_motivo);
 END;
$$;

CREATE PROCEDURE sp_finalizaasignacion(
   IN p_id_asignacion BIGINT
)
LANGUAGE plpgsql
AS $$
 BEGIN
    UPDATE asignaciones SET
         estado = 'finalizada',
         fecha_fin = CURRENT_DATE
     WHERE id_asignacion = p_id_asignacion
       AND estado = 'activa';

    UPDATE planes_terapeuticos SET
         estado = 'cerrado'
     WHERE id_asignacion = p_id_asignacion
       AND estado = 'vigente';

    UPDATE sesiones SET
         estado = 'cancelada'
     WHERE id_asignacion = p_id_asignacion
       AND fecha_hora > CURRENT_TIMESTAMP
       AND estado IN ('programada', 'confirmada');
 END;
$$;

CREATE PROCEDURE sp_asignacionesactivas(
   OUT p_asignaciones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_asignaciones := 'cursor_activas';

    OPEN p_asignaciones FOR
      SELECT a.id_asignacion, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
      ORDER BY p.codigo_paciente;
END;
$$;

CREATE PROCEDURE sp_obtenerplanes(
   OUT p_planes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_planes := 'cursor_planes';

    OPEN p_planes FOR
      SELECT pl.id_plan, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             pl.objetivo_general, pl.enfoque,
             pl.fecha_inicio, pl.fecha_revision,
             pl.estado,
             (SELECT COUNT(*) FROM objetivos o WHERE o.id_plan = pl.id_plan),
             p.id_paciente
      FROM planes_terapeuticos pl
      JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      ORDER BY pl.estado DESC, pl.fecha_revision;
END;
$$;

CREATE PROCEDURE sp_asignacionessinplan(
   OUT p_asignaciones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_asignaciones := 'cursor_sinplan';

    OPEN p_asignaciones FOR
      SELECT a.id_asignacion, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
        AND NOT EXISTS (SELECT 1 FROM planes_terapeuticos pl
                         WHERE pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente')
      ORDER BY p.codigo_paciente;
END;
$$;

CREATE PROCEDURE sp_insertaplan(
   IN p_id_asignacion BIGINT,
   IN p_objetivo_general TEXT,
   IN p_enfoque VARCHAR(50),
   IN p_fecha_revision DATE
)
LANGUAGE plpgsql
AS $$
 BEGIN
    INSERT INTO planes_terapeuticos (id_asignacion, objetivo_general, enfoque, fecha_revision)
    VALUES (p_id_asignacion, p_objetivo_general, p_enfoque, p_fecha_revision);
 END;
$$;

CREATE PROCEDURE sp_planesvigentes(
   OUT p_planes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_planes := 'cursor_planesvigentes';

    OPEN p_planes FOR
      SELECT pl.id_plan, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             pl.objetivo_general
      FROM planes_terapeuticos pl
      JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      WHERE pl.estado = 'vigente'
      ORDER BY p.codigo_paciente;
END;
$$;

CREATE PROCEDURE sp_insertaobjetivo(
   IN p_id_plan BIGINT,
   IN p_descripcion VARCHAR(300),
   IN p_indicador VARCHAR(150),
   IN p_inicial NUMERIC(8,2),
   IN p_meta NUMERIC(8,2),
   IN p_fecha_objetivo DATE
)
LANGUAGE plpgsql
AS $$
 BEGIN
    INSERT INTO objetivos (id_plan, descripcion, indicador, valor_inicial, valor_meta, fecha_objetivo)
    VALUES (p_id_plan, p_descripcion, p_indicador, p_inicial, p_meta, p_fecha_objetivo);
 END;
$$;

CREATE PROCEDURE sp_actualizaobjetivo(
   IN p_id_objetivo BIGINT,
   IN p_valor NUMERIC(8,2)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_inicial NUMERIC;
    v_meta    NUMERIC;
    v_pct     NUMERIC;
BEGIN
    SELECT valor_inicial, valor_meta INTO v_inicial, v_meta
      FROM objetivos WHERE id_objetivo = p_id_objetivo;

    v_pct := fn_porcentaje_avance(v_inicial, v_meta, p_valor);

    INSERT INTO avances_objetivo (id_objetivo, valor_observado)
    VALUES (p_id_objetivo, p_valor);

    IF v_pct >= 100 THEN
        UPDATE objetivos SET valor_actual = p_valor, estado = 'logrado',
               fecha_actualizacion = CURRENT_TIMESTAMP
         WHERE id_objetivo = p_id_objetivo;
    ELSE
        UPDATE objetivos SET valor_actual = p_valor, estado = 'en_progreso',
               fecha_actualizacion = CURRENT_TIMESTAMP
         WHERE id_objetivo = p_id_objetivo;
    END IF;

    RAISE NOTICE 'Objetivo %: avance %', p_id_objetivo, v_pct;
END;
$$;

CREATE PROCEDURE sp_obtenersesiones(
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

CREATE PROCEDURE sp_proximassesiones(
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

CREATE PROCEDURE sp_resumeninicio(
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

CREATE PROCEDURE sp_insertasesion(
   IN p_id_asignacion BIGINT,
   IN p_fecha_hora TIMESTAMP,
   IN p_duracion SMALLINT,
   IN p_modalidad VARCHAR(20),
   IN p_motivo VARCHAR(200)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_numero INTEGER;
BEGIN
    SELECT COALESCE(MAX(numero_sesion), 0) + 1 INTO v_numero
      FROM sesiones WHERE id_asignacion = p_id_asignacion;

    INSERT INTO sesiones (id_asignacion, numero_sesion, fecha_hora, duracion_min, modalidad, motivo)
    VALUES (p_id_asignacion, v_numero, p_fecha_hora, p_duracion, p_modalidad, p_motivo);
END;
$$;

CREATE PROCEDURE sp_actualizaestadosesion(
   IN p_id_sesion BIGINT,
   IN p_estado VARCHAR(20)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM sesiones WHERE id_sesion = p_id_sesion;

    IF v_estado = 'cerrada' THEN
        RAISE NOTICE 'La sesion % ya esta cerrada y no se puede modificar', p_id_sesion;
    ELSE
        UPDATE sesiones SET estado = p_estado WHERE id_sesion = p_id_sesion;
    END IF;
END;
$$;

CREATE PROCEDURE sp_acuerdospaciente(
    IN p_id_paciente BIGINT,
    OUT p_acuerdos REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_acuerdos := 'cursor_acuerdos';

    OPEN p_acuerdos FOR
      SELECT ac.id_acuerdo, ac.descripcion,
             s.numero_sesion, ac.fecha_limite,
             ac.estado,
             CASE WHEN ac.estado = 'pendiente' AND ac.fecha_limite < CURRENT_DATE
                  THEN true ELSE false END
      FROM acuerdos ac
      JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      WHERE a.id_paciente = p_id_paciente
      ORDER BY ac.estado DESC, ac.fecha_limite;
END;
$$;

CREATE PROCEDURE sp_insertaacuerdo(
   IN p_id_sesion BIGINT,
   IN p_descripcion VARCHAR(300),
   IN p_fecha_limite DATE
)
LANGUAGE plpgsql
AS $$
 BEGIN
    INSERT INTO acuerdos (id_sesion, descripcion, fecha_limite)
    VALUES (p_id_sesion, p_descripcion, p_fecha_limite);
 END;
$$;

CREATE PROCEDURE sp_actualizaacuerdo(
   IN p_id_acuerdo BIGINT,
   IN p_estado VARCHAR(20)
)
LANGUAGE plpgsql
AS $$
 BEGIN
    UPDATE acuerdos SET estado = p_estado WHERE id_acuerdo = p_id_acuerdo;
 END;
$$;

CREATE PROCEDURE sp_obtenerpendientes(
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
