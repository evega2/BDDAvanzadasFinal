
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
             p.fecha_nacimiento, EXTRACT(YEAR FROM AGE(CURRENT_DATE, p.fecha_nacimiento))::INTEGER,
             g.texto, p.telefono, p.estado,
             t.nombres || ' ' || t.apellidos,
             COUNT(DISTINCT x.id_asignacion), e.texto
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN asignaciones x ON x.id_paciente = p.id_paciente
      LEFT JOIN generos g      ON g.valor = p.genero
      JOIN estados_paciente e  ON e.valor = p.estado
      GROUP BY p.id_paciente, t.nombres, t.apellidos, g.texto, e.texto
      ORDER BY p.id_paciente;
END;
$$;

CREATE PROCEDURE sp_cuentapacientes(
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total FROM pacientes;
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
DECLARE
  v_asignaciones BIGINT;
BEGIN
  SELECT COUNT(*) INTO v_asignaciones FROM asignaciones WHERE id_paciente = p_id_paciente;

  IF v_asignaciones > 0 THEN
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
DECLARE
    v_terapeuta  TEXT;
    v_total      BIGINT;
    v_asistidas  BIGINT;
    v_faltas     BIGINT;
    v_canceladas BIGINT;
    v_ultima     TEXT;
    v_proxima    TEXT;
    v_objetivos  BIGINT;
    v_acuerdos   BIGINT;
BEGIN
    p_resumen := 'cursor_resumen';

    SELECT t.nombres || ' ' || t.apellidos INTO v_terapeuta
      FROM asignaciones a
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
     WHERE a.id_paciente = p_id_paciente AND a.estado = 'activa';

    SELECT COUNT(*) INTO v_total
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente;

    SELECT COUNT(*) INTO v_asistidas
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cerrada';

    SELECT COUNT(*) INTO v_faltas
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'no_asistio';

    SELECT COUNT(*) INTO v_canceladas
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cancelada';

    SELECT to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') INTO v_ultima
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cerrada';

    SELECT to_char(MIN(s.fecha_hora), 'DD/MM HH24:MI') INTO v_proxima
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente
       AND s.fecha_hora > CURRENT_TIMESTAMP
       AND s.estado IN ('programada', 'confirmada');

    SELECT COUNT(*) INTO v_objetivos
      FROM objetivos o
      JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND pl.estado = 'vigente';

    SELECT COUNT(*) INTO v_acuerdos
      FROM acuerdos ac
      JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente;

    OPEN p_resumen FOR
      SELECT p.id_paciente, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             EXTRACT(YEAR FROM AGE(CURRENT_DATE, p.fecha_nacimiento))::INTEGER, p.estado,
             v_terapeuta,
             v_total, v_asistidas, v_faltas, v_canceladas,
             v_ultima, v_proxima,
             fn_adherencia(p.id_paciente),
             e.texto, v_total - 10,
             v_objetivos, v_acuerdos
      FROM pacientes p
      JOIN estados_paciente e ON e.valor = p.estado
      WHERE p.id_paciente = p_id_paciente;
END;
$$;

-- Las 10 sesiones mas recientes del paciente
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
             to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI'), m.texto,
             s.estado, t.nombres || ' ' || t.apellidos,
             e.texto
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      JOIN modalidades m  ON m.valor = s.modalidad
      JOIN estados_sesion e ON e.valor = s.estado
      WHERE a.id_paciente = p_id_paciente
      ORDER BY s.fecha_hora DESC, s.id_sesion DESC
      LIMIT 10;
END;
$$;

-- Las sesiones anteriores a las 10 mas recientes
CREATE PROCEDURE sp_sesionesanteriores(
    IN p_id_paciente BIGINT,
    OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_sesionesanteriores';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, s.numero_sesion,
             to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI'), m.texto,
             s.estado, t.nombres || ' ' || t.apellidos,
             e.texto
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      JOIN modalidades m  ON m.valor = s.modalidad
      JOIN estados_sesion e ON e.valor = s.estado
      WHERE a.id_paciente = p_id_paciente
      ORDER BY s.fecha_hora DESC, s.id_sesion DESC
      OFFSET 10;
END;
$$;

-- Sesiones cerradas del paciente, para agregarles un acuerdo
CREATE PROCEDURE sp_sesionescerradas(
    IN p_id_paciente BIGINT,
    OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_sesionescerradas';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, s.numero_sesion,
             to_char(s.fecha_hora, 'DD/MM/YYYY')
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      WHERE a.id_paciente = p_id_paciente
        AND s.estado = 'cerrada'
      ORDER BY s.fecha_hora DESC, s.id_sesion DESC;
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
             o.indicador, o.valor_inicial::FLOAT8,
             o.valor_meta::FLOAT8, o.valor_actual::FLOAT8,
             fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual),
             o.estado, to_char(o.fecha_objetivo, 'DD/MM/YYYY')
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
             COUNT(a.id_asignacion), e.texto
      FROM terapeutas t
      JOIN areas ar            ON ar.id_area = t.id_area
      LEFT JOIN asignaciones a ON a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa'
      JOIN estados_terapeuta e ON e.valor = t.estado
      GROUP BY t.id_terapeuta, ar.nombre, e.texto
      ORDER BY t.id_terapeuta;
END;
$$;

CREATE PROCEDURE sp_cuentaterapeutas(
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total FROM terapeutas;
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

CREATE PROCEDURE sp_casosactivos(
   OUT p_asignaciones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_asignaciones := 'cursor_casosactivos';

    OPEN p_asignaciones FOR
      SELECT a.id_asignacion, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             to_char(a.fecha_inicio, 'DD/MM/YYYY'), to_char(a.fecha_fin, 'DD/MM/YYYY'),
             a.motivo, a.estado,
             p.id_paciente, e.texto
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      JOIN estados_asignacion e ON e.valor = a.estado
      WHERE a.estado = 'activa'
      ORDER BY a.fecha_inicio DESC, a.id_asignacion;
END;
$$;

CREATE PROCEDURE sp_casoscerrados(
   OUT p_asignaciones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_asignaciones := 'cursor_casoscerrados';

    OPEN p_asignaciones FOR
      SELECT a.id_asignacion, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             to_char(a.fecha_inicio, 'DD/MM/YYYY'), to_char(a.fecha_fin, 'DD/MM/YYYY'),
             a.motivo, a.estado,
             p.id_paciente, e.texto
      FROM asignaciones a
      JOIN pacientes p  ON p.id_paciente = a.id_paciente
      JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      JOIN estados_asignacion e ON e.valor = a.estado
      WHERE a.estado <> 'activa'
      ORDER BY a.estado, a.fecha_inicio DESC, a.id_asignacion;
END;
$$;

CREATE PROCEDURE sp_cuentacasos(
   OUT p_activos BIGINT,
   OUT p_cerrados BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_activos FROM asignaciones WHERE estado = 'activa';
    SELECT COUNT(*) INTO p_cerrados FROM asignaciones WHERE estado <> 'activa';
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
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      WHERE p.estado = 'activo'
        AND a.id_asignacion IS NULL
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
             pl.fecha_inicio, to_char(pl.fecha_revision, 'DD/MM/YYYY'),
             pl.estado,
             COUNT(o.id_objetivo),
             p.id_paciente, e.texto,
             pl.estado = 'vigente' AND pl.fecha_revision < CURRENT_DATE
      FROM planes_terapeuticos pl
      JOIN asignaciones a    ON a.id_asignacion = pl.id_asignacion
      JOIN pacientes p       ON p.id_paciente = a.id_paciente
      JOIN terapeutas t      ON t.id_terapeuta = a.id_terapeuta
      JOIN estados_plan e    ON e.valor = pl.estado
      LEFT JOIN objetivos o  ON o.id_plan = pl.id_plan
      GROUP BY pl.id_plan, p.codigo_paciente, p.nombres, p.apellidos,
               t.nombres, t.apellidos, p.id_paciente, e.texto
      ORDER BY pl.estado DESC, pl.fecha_revision, pl.id_plan;
END;
$$;

CREATE PROCEDURE sp_cuentaplanesvigentes(
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total FROM planes_terapeuticos WHERE estado = 'vigente';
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
      LEFT JOIN planes_terapeuticos pl ON pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente'
      WHERE a.estado = 'activa'
        AND pl.id_plan IS NULL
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

-- Agenda: dias con sesiones de hoy en adelante
CREATE PROCEDURE sp_diasproximos(
   OUT p_dias REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_dias := 'cursor_diasproximos';

    OPEN p_dias FOR
      SELECT DISTINCT s.fecha_hora::DATE, s.fecha_hora::DATE = CURRENT_DATE,
             d.nombre, to_char(s.fecha_hora, 'DD/MM/YYYY')
      FROM sesiones s
      JOIN dias_semana d ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE
      ORDER BY s.fecha_hora::DATE;
END;
$$;

CREATE PROCEDURE sp_agendaproximas(
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_agendaproximas';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, to_char(s.fecha_hora, 'HH24:MI'),
             p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             s.numero_sesion, m.texto,
             s.estado, p.id_paciente,
             s.fecha_hora::DATE, e.texto
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      JOIN modalidades m  ON m.valor = s.modalidad
      JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.fecha_hora >= CURRENT_DATE
      ORDER BY s.fecha_hora, s.id_sesion;
END;
$$;

CREATE PROCEDURE sp_cuentaagenda(
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total FROM sesiones WHERE fecha_hora >= CURRENT_DATE;
END;
$$;

-- Agenda: dias con sesiones de los ultimos 14 dias, del mas reciente al mas antiguo
CREATE PROCEDURE sp_diaspasados(
   OUT p_dias REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_dias := 'cursor_diaspasados';

    OPEN p_dias FOR
      SELECT DISTINCT s.fecha_hora::DATE, d.nombre, to_char(s.fecha_hora, 'DD/MM/YYYY')
      FROM sesiones s
      JOIN dias_semana d ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE - 14
        AND s.fecha_hora < CURRENT_DATE
      ORDER BY s.fecha_hora::DATE DESC;
END;
$$;

CREATE PROCEDURE sp_agendapasadas(
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_agendapasadas';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, to_char(s.fecha_hora, 'HH24:MI'),
             p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             s.numero_sesion, m.texto,
             s.estado, p.id_paciente,
             s.fecha_hora::DATE, e.texto,
             s.estado IN ('programada', 'confirmada', 'en_curso')
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      JOIN modalidades m  ON m.valor = s.modalidad
      JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.fecha_hora >= CURRENT_DATE - 14
        AND s.fecha_hora < CURRENT_DATE
      ORDER BY s.fecha_hora, s.id_sesion;
END;
$$;

-- Las primeras 8 sesiones de los proximos 7 dias, para la pagina de inicio
CREATE PROCEDURE sp_proximassesiones(
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_proximas';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, to_char(s.fecha_hora, 'HH24:MI'),
             p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             m.texto, s.estado,
             p.id_paciente,
             s.fecha_hora::DATE = CURRENT_DATE,
             d.nombre || ' ' || to_char(s.fecha_hora, 'DD/MM'),
             e.texto
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN pacientes p    ON p.id_paciente = a.id_paciente
      JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      JOIN modalidades m  ON m.valor = s.modalidad
      JOIN estados_sesion e ON e.valor = s.estado
      JOIN dias_semana d  ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE
        AND s.fecha_hora < CURRENT_DATE + 7
        AND s.estado IN ('programada', 'confirmada', 'en_curso')
      ORDER BY s.fecha_hora, s.id_sesion
      LIMIT 8;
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
    SELECT MAX(numero_sesion) INTO v_numero
      FROM sesiones WHERE id_asignacion = p_id_asignacion;

    IF v_numero IS NULL THEN
        v_numero := 0;
    END IF;

    INSERT INTO sesiones (id_asignacion, numero_sesion, fecha_hora, duracion_min, modalidad, motivo)
    VALUES (p_id_asignacion, v_numero + 1, p_fecha_hora, p_duracion, p_modalidad, p_motivo);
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
             s.numero_sesion, to_char(ac.fecha_limite, 'DD/MM/YYYY'),
             ac.estado,
             ac.estado = 'pendiente' AND ac.fecha_limite < CURRENT_DATE,
             e.texto
      FROM acuerdos ac
      JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      JOIN estados_acuerdo e ON e.valor = ac.estado
      WHERE a.id_paciente = p_id_paciente
      ORDER BY ac.estado DESC, ac.fecha_limite, ac.id_acuerdo;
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

-- =====================================================================
-- Pendientes: una vista por tipo, y un SP que lee cada vista
-- =====================================================================
CREATE VIEW v_pend_sesiones AS
  SELECT p.codigo_paciente,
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
    AND s.estado IN ('programada', 'confirmada', 'en_curso');

CREATE VIEW v_pend_sinsesion AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         CURRENT_DATE - MAX(s.fecha_hora)::DATE AS dias,
         MAX(s.fecha_hora)::DATE AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM asignaciones a
  JOIN pacientes p     ON p.id_paciente = a.id_paciente
  JOIN terapeutas t    ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN sesiones s ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 30
  GROUP BY p.codigo_paciente, t.nombres, t.apellidos, p.id_paciente, p.nombres, p.apellidos
  HAVING MAX(s.fecha_hora) IS NULL OR MAX(s.fecha_hora) < CURRENT_DATE - 30;

CREATE VIEW v_pend_acuerdos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         ac.descripcion AS detalle,
         ac.fecha_limite AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM acuerdos ac
  JOIN sesiones s     ON s.id_sesion = ac.id_sesion
  JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
  JOIN pacientes p    ON p.id_paciente = a.id_paciente
  JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE a.estado = 'activa'
    AND ac.estado = 'pendiente'
    AND ac.fecha_limite < CURRENT_DATE;

CREATE VIEW v_pend_sinplan AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Asignado desde ' || to_char(a.fecha_inicio, 'DD/MM/YYYY') AS detalle,
         a.fecha_inicio AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM asignaciones a
  JOIN pacientes p  ON p.id_paciente = a.id_paciente
  JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN planes_terapeuticos pl ON pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 14
    AND pl.id_plan IS NULL;

CREATE VIEW v_pend_planes AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Revisión programada para ' || to_char(pl.fecha_revision, 'DD/MM/YYYY') AS detalle,
         pl.fecha_revision AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM planes_terapeuticos pl
  JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
  JOIN pacientes p    ON p.id_paciente = a.id_paciente
  JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND pl.fecha_revision < CURRENT_DATE;

CREATE VIEW v_pend_objetivos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         o.descripcion || ' (' ||
           fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual) || ' %)' AS detalle,
         o.fecha_objetivo AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente
  FROM objetivos o
  JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
  JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
  JOIN pacientes p            ON p.id_paciente = a.id_paciente
  JOIN terapeutas t           ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND o.fecha_objetivo < CURRENT_DATE
    AND o.estado IN ('pendiente', 'en_progreso');

CREATE PROCEDURE sp_pendsesiones(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsesiones';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_sesiones
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendsinsesion(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsinsesion';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, dias, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_sinsesion
      ORDER BY fecha, id_paciente;
END;
$$;

CREATE PROCEDURE sp_pendacuerdos(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendacuerdos';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_acuerdos
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendsinplan(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsinplan';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_sinplan
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendplanes(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendplanes';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_planes
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendobjetivos(
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendobjetivos';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_objetivos
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

-- Indicadores de la pagina de inicio y cuantos pendientes hay de cada tipo
CREATE PROCEDURE sp_resumeninicio(
   OUT p_resumen REFCURSOR
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_pacientes   BIGINT;
    v_casos       BIGINT;
    v_hoy         BIGINT;
    v_semana      BIGINT;
    v_adherencia  NUMERIC;
    v_sinasignar  BIGINT;
    v_dia         VARCHAR(20);
    v_mes         VARCHAR(20);
    v_sesiones    BIGINT;
    v_sinsesion   BIGINT;
    v_acuerdos    BIGINT;
    v_sinplan     BIGINT;
    v_planes      BIGINT;
    v_objetivos   BIGINT;
BEGIN
    p_resumen := 'cursor_inicio';

    SELECT COUNT(*) INTO v_pacientes FROM pacientes WHERE estado = 'activo';

    SELECT COUNT(*) INTO v_casos FROM asignaciones WHERE estado = 'activa';

    SELECT COUNT(*) INTO v_hoy FROM sesiones
     WHERE fecha_hora::DATE = CURRENT_DATE
       AND estado IN ('programada', 'confirmada', 'en_curso');

    SELECT COUNT(*) INTO v_semana FROM sesiones
     WHERE fecha_hora >= CURRENT_DATE AND fecha_hora < CURRENT_DATE + 7
       AND estado IN ('programada', 'confirmada', 'en_curso');

    SELECT ROUND(AVG(fn_adherencia(id_paciente)), 1) INTO v_adherencia
      FROM asignaciones WHERE estado = 'activa';

    SELECT COUNT(*) INTO v_sinasignar
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
     WHERE p.estado = 'activo'
       AND a.id_asignacion IS NULL;

    -- Fecha de hoy en texto, por ejemplo: Lunes 19 de octubre de 2026
    SELECT nombre INTO v_dia FROM dias_semana WHERE numero = EXTRACT(ISODOW FROM CURRENT_DATE);
    SELECT nombre INTO v_mes FROM meses WHERE numero = EXTRACT(MONTH FROM CURRENT_DATE);

    SELECT COUNT(*) INTO v_sesiones FROM v_pend_sesiones;
    SELECT COUNT(*) INTO v_sinsesion FROM v_pend_sinsesion;
    SELECT COUNT(*) INTO v_acuerdos FROM v_pend_acuerdos;
    SELECT COUNT(*) INTO v_sinplan FROM v_pend_sinplan;
    SELECT COUNT(*) INTO v_planes FROM v_pend_planes;
    SELECT COUNT(*) INTO v_objetivos FROM v_pend_objetivos;

    OPEN p_resumen FOR
      SELECT v_pacientes, v_casos, v_hoy, v_semana, v_adherencia, v_sinasignar,
             v_dia || ' ' || EXTRACT(DAY FROM CURRENT_DATE)::INTEGER || ' de ' || v_mes
                   || ' de ' || EXTRACT(YEAR FROM CURRENT_DATE)::INTEGER,
             v_sesiones + v_sinsesion + v_acuerdos + v_sinplan + v_planes + v_objetivos,
             v_sesiones, v_sinsesion, v_acuerdos, v_sinplan, v_planes, v_objetivos,
             v_semana - 8;
END;
$$;
