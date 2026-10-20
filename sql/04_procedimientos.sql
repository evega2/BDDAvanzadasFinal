-- =====================================================================
-- Funcion
-- =====================================================================

-- Dos sesiones del mismo terapeuta se traslapan si una empieza antes de que termine la otra.
-- Es una FUNCTION (regresa un valor y se usa dentro de una expresion), no un PROCEDURE.
CREATE OR REPLACE FUNCTION fn_hay_traslape(
    p_id_asignacion BIGINT,
    p_fecha_hora    TIMESTAMP,
    p_duracion      INTEGER,
    p_id_sesion     BIGINT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_terapeuta BIGINT;
    v_choques   BIGINT;
BEGIN
    SELECT id_terapeuta INTO v_terapeuta FROM asignaciones WHERE id_asignacion = p_id_asignacion;

    SELECT COUNT(*) INTO v_choques
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_terapeuta = v_terapeuta
       AND s.estado IN ('programada', 'confirmada', 'en_curso')
       AND (p_id_sesion IS NULL OR s.id_sesion <> p_id_sesion)
       AND s.fecha_hora < p_fecha_hora + p_duracion * INTERVAL '1 minute'
       AND p_fecha_hora < s.fecha_hora + s.duracion_min * INTERVAL '1 minute';

    RETURN v_choques > 0;
END;
$$;


-- =====================================================================
-- Inicio de sesion
-- =====================================================================

-- La contraseña se compara en Flask con check_password_hash: aqui solo se lee el hash
CREATE PROCEDURE sp_login(
   IN p_usuario VARCHAR(50),
   OUT p_login REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_login := 'cursor_login';

    OPEN p_login FOR
      SELECT u.id_usuario, u.contrasena_hash,
             r.nombre, u.id_terapeuta,
             u.activo
      FROM usuarios u
      INNER JOIN roles r ON r.id_rol = u.id_rol
      WHERE u.usuario = p_usuario;
END;
$$;


-- =====================================================================
-- Pacientes
-- =====================================================================

-- p_busqueda: nombre, apellido o codigo (NULL = sin filtro)
-- p_estado: activo, inactivo o alta (NULL = todos)
CREATE PROCEDURE sp_obtenerpacientes(
   IN p_busqueda VARCHAR(100),
   IN p_estado VARCHAR(20),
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
             e.texto
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN generos g      ON g.valor = p.genero
      INNER JOIN estados_paciente e ON e.valor = p.estado
      WHERE (p_estado IS NULL OR p.estado = p_estado)
        AND (p_busqueda IS NULL
             OR p.nombres || ' ' || p.apellidos ILIKE '%' || p_busqueda || '%'
             OR p.codigo_paciente ILIKE '%' || p_busqueda || '%')
      ORDER BY p.id_paciente;
END;
$$;

-- Un paciente con su terapeuta actual. Lo usan el expediente y el formulario de edicion.
CREATE PROCEDURE sp_obtenerpaciente(
   IN p_id_paciente BIGINT,
   OUT p_paciente REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_paciente := 'cursor_paciente';

    OPEN p_paciente FOR
      SELECT p.id_paciente, p.nombres, p.apellidos, p.fecha_nacimiento, p.genero,
             p.email, p.telefono, p.direccion, p.contacto_emergencia, p.telefono_emergencia,
             p.estado, p.codigo_paciente,
             a.id_terapeuta, t.nombres || ' ' || t.apellidos,
             e.texto, EXTRACT(YEAR FROM AGE(CURRENT_DATE, p.fecha_nacimiento))::INTEGER,
             g.texto
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN generos g      ON g.valor = p.genero
      INNER JOIN estados_paciente e ON e.valor = p.estado
      WHERE p.id_paciente = p_id_paciente;
END;
$$;

-- Registra al paciente, su consentimiento y su caso con el terapeuta elegido,
-- todo en la misma transaccion: si algo falla no se guarda nada.
-- Rechaza un posible duplicado: mismo nombre completo y misma fecha de nacimiento.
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
   IN p_acepta_tratamiento BOOLEAN,
   IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_paciente BIGINT;
    v_duplicado   VARCHAR(20);
    v_terapeuta   VARCHAR(20);
BEGIN
    IF p_acepta_tratamiento IS NULL OR p_acepta_tratamiento = false THEN
        RAISE EXCEPTION 'El paciente debe aceptar el consentimiento de tratamiento';
    END IF;

    IF p_fecha > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de nacimiento no puede ser futura';
    END IF;

    SELECT codigo_paciente INTO v_duplicado
      FROM pacientes
     WHERE lower(nombres) = lower(p_nombres)
       AND lower(apellidos) = lower(p_apellidos)
       AND fecha_nacimiento = p_fecha;

    IF v_duplicado IS NOT NULL THEN
        RAISE EXCEPTION 'Ya existe un paciente con ese nombre y fecha de nacimiento (%)', v_duplicado;
    END IF;

    SELECT estado INTO v_terapeuta FROM terapeutas WHERE id_terapeuta = p_id_terapeuta;

    IF v_terapeuta IS NULL OR v_terapeuta <> 'activo' THEN
        RAISE EXCEPTION 'El terapeuta elegido no está activo';
    END IF;

    INSERT INTO pacientes (nombres, apellidos, fecha_nacimiento, genero, email, telefono,
                           direccion, contacto_emergencia, telefono_emergencia)
    VALUES (p_nombres, p_apellidos, p_fecha, p_genero, p_mail, p_tel,
            p_dir, p_contacto, p_tel_emergencia)
    RETURNING id_paciente INTO v_id_paciente;

    INSERT INTO consentimientos (id_paciente, acepta_tratamiento)
    VALUES (v_id_paciente, p_acepta_tratamiento);

    INSERT INTO asignaciones (id_paciente, id_terapeuta)
    VALUES (v_id_paciente, p_id_terapeuta);
END;
$$;

-- Actualiza los datos del paciente y su terapeuta.
-- Si no tenia caso activo se le abre uno; si ya tenia, el caso pasa al terapeuta elegido.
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
  IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado     VARCHAR(20);
    v_terapeuta  VARCHAR(20);
    v_caso       BIGINT;
BEGIN
    SELECT estado INTO v_estado FROM pacientes WHERE id_paciente = p_id_paciente;

    IF v_estado IS NULL OR v_estado <> 'activo' THEN
        RAISE EXCEPTION 'Solo se pueden editar pacientes activos';
    END IF;

    IF p_fecha_nacimiento > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de nacimiento no puede ser futura';
    END IF;

    SELECT estado INTO v_terapeuta FROM terapeutas WHERE id_terapeuta = p_id_terapeuta;

    IF v_terapeuta IS NULL OR v_terapeuta <> 'activo' THEN
        RAISE EXCEPTION 'El terapeuta elegido no está activo';
    END IF;

    UPDATE pacientes SET
         nombres = p_nombres,
         apellidos = p_apellidos,
         fecha_nacimiento = p_fecha_nacimiento,
         genero = p_genero,
         email = p_email,
         telefono = p_telefono,
         direccion = p_direccion,
         contacto_emergencia = p_contacto,
         telefono_emergencia = p_tel_emergencia
     WHERE id_paciente = p_id_paciente;

    SELECT id_asignacion INTO v_caso FROM asignaciones
     WHERE id_paciente = p_id_paciente AND estado = 'activa';

    IF v_caso IS NULL THEN
        INSERT INTO asignaciones (id_paciente, id_terapeuta)
        VALUES (p_id_paciente, p_id_terapeuta);
    ELSE
        UPDATE asignaciones SET id_terapeuta = p_id_terapeuta WHERE id_asignacion = v_caso;
    END IF;
END;
$$;

-- Baja logica: el paciente queda inactivo, su caso se cierra y se cancelan sus sesiones
-- futuras. No se borra nada, asi que su historial se conserva.
CREATE PROCEDURE sp_bajapaciente(
  IN p_id_paciente BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM pacientes WHERE id_paciente = p_id_paciente;

    IF v_estado IS NULL THEN
        RAISE EXCEPTION 'No existe el paciente %', p_id_paciente;
    END IF;

    IF v_estado <> 'activo' THEN
        RAISE EXCEPTION 'El paciente ya está dado de baja';
    END IF;

    UPDATE pacientes SET estado = 'inactivo' WHERE id_paciente = p_id_paciente;

    -- Primero las sesiones (la subconsulta busca el caso que todavia esta activo)
    UPDATE sesiones SET estado = 'cancelada'
     WHERE id_asignacion IN (SELECT id_asignacion FROM asignaciones
                              WHERE id_paciente = p_id_paciente AND estado = 'activa')
       AND fecha_hora > CURRENT_TIMESTAMP
       AND estado IN ('programada', 'confirmada');

    UPDATE asignaciones SET
         estado = 'finalizada',
         fecha_fin = CURRENT_DATE
     WHERE id_paciente = p_id_paciente
       AND estado = 'activa';
END;
$$;


-- =====================================================================
-- Terapeutas
-- =====================================================================

CREATE PROCEDURE sp_obtenerterapeuta(
   IN p_id_terapeuta BIGINT,
   OUT p_terapeuta REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_terapeuta := 'cursor_terapeuta';

    OPEN p_terapeuta FOR
      SELECT t.id_terapeuta, t.nombres, t.apellidos, t.cedula_profesional,
             t.email, t.telefono, t.id_area, ar.nombre,
             t.estado, e.texto,
             to_char(t.fecha_registro, 'DD/MM/YYYY'),
             (SELECT COUNT(*) FROM asignaciones a
               WHERE a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa'),
             u.usuario
      FROM terapeutas t
      INNER JOIN areas ar            ON ar.id_area = t.id_area
      INNER JOIN estados_terapeuta e ON e.valor = t.estado
      LEFT JOIN usuarios u           ON u.id_terapeuta = t.id_terapeuta
      WHERE t.id_terapeuta = p_id_terapeuta;
END;
$$;

-- La cedula y el email no se pueden repetir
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
DECLARE
    v_repetidos BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_repetidos FROM terapeutas WHERE cedula_profesional = p_cedula;

    IF v_repetidos > 0 THEN
        RAISE EXCEPTION 'Ya hay un terapeuta con la cédula %', p_cedula;
    END IF;

    SELECT COUNT(*) INTO v_repetidos FROM terapeutas WHERE email = p_mail;

    IF v_repetidos > 0 THEN
        RAISE EXCEPTION 'Ya hay un terapeuta con el email %', p_mail;
    END IF;

    INSERT INTO terapeutas (nombres, apellidos, cedula_profesional, email, telefono, id_area)
    VALUES (p_nombres, p_apellidos, p_cedula, p_mail, p_tel, p_area);
END;
$$;

CREATE PROCEDURE sp_actualizaterapeuta(
   IN p_id_terapeuta BIGINT,
   IN p_nombres VARCHAR(100),
   IN p_apellidos VARCHAR(100),
   IN p_cedula VARCHAR(50),
   IN p_mail VARCHAR(150),
   IN p_tel VARCHAR(30),
   IN p_area BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_repetidos BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_repetidos FROM terapeutas
     WHERE cedula_profesional = p_cedula AND id_terapeuta <> p_id_terapeuta;

    IF v_repetidos > 0 THEN
        RAISE EXCEPTION 'Ya hay un terapeuta con la cédula %', p_cedula;
    END IF;

    SELECT COUNT(*) INTO v_repetidos FROM terapeutas
     WHERE email = p_mail AND id_terapeuta <> p_id_terapeuta;

    IF v_repetidos > 0 THEN
        RAISE EXCEPTION 'Ya hay un terapeuta con el email %', p_mail;
    END IF;

    UPDATE terapeutas SET
         nombres = p_nombres,
         apellidos = p_apellidos,
         cedula_profesional = p_cedula,
         email = p_mail,
         telefono = p_tel,
         id_area = p_area
     WHERE id_terapeuta = p_id_terapeuta;
END;
$$;

-- Baja logica del terapeuta y de su usuario.
-- No se da de baja a quien todavia tiene pacientes: primero hay que pasarlos a otro terapeuta.
CREATE PROCEDURE sp_bajaterapeuta(
   IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado VARCHAR(20);
    v_casos  BIGINT;
BEGIN
    SELECT estado INTO v_estado FROM terapeutas WHERE id_terapeuta = p_id_terapeuta;

    IF v_estado IS NULL OR v_estado <> 'activo' THEN
        RAISE EXCEPTION 'El terapeuta ya está dado de baja';
    END IF;

    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE id_terapeuta = p_id_terapeuta AND estado = 'activa';

    IF v_casos > 0 THEN
        RAISE EXCEPTION 'El terapeuta tiene % pacientes activos; asígnalos a otro terapeuta antes de darlo de baja', v_casos;
    END IF;

    UPDATE terapeutas SET estado = 'inactivo' WHERE id_terapeuta = p_id_terapeuta;
    UPDATE usuarios SET activo = false WHERE id_terapeuta = p_id_terapeuta;
END;
$$;


-- =====================================================================
-- Sesiones
-- =====================================================================

-- Sesiones de los ultimos 14 dias en adelante.
-- p_id_terapeuta y p_estado: NULL = sin filtro
CREATE PROCEDURE sp_obtenersesiones(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
   OUT p_sesiones REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesiones := 'cursor_sesiones';

    OPEN p_sesiones FOR
      SELECT s.id_sesion, to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI'),
             p.codigo_paciente, p.nombres || ' ' || p.apellidos,
             t.nombres || ' ' || t.apellidos,
             s.numero_sesion, m.texto,
             s.estado, p.id_paciente, e.texto
      FROM sesiones s
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.fecha_hora >= CURRENT_DATE - 14
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR s.estado = p_estado)
      ORDER BY s.fecha_hora, s.id_sesion;
END;
$$;

CREATE PROCEDURE sp_obtenersesion(
   IN p_id_sesion BIGINT,
   OUT p_sesion REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_sesion := 'cursor_sesion';

    OPEN p_sesion FOR
      SELECT s.id_sesion, s.numero_sesion,
             to_char(s.fecha_hora, 'DD/MM/YYYY HH24:MI'),
             to_char(s.fecha_hora, 'YYYY-MM-DD"T"HH24:MI'),
             s.duracion_min, s.modalidad, m.texto,
             s.motivo, s.estado, e.texto,
             p.id_paciente, p.nombres || ' ' || p.apellidos, p.codigo_paciente,
             t.nombres || ' ' || t.apellidos, a.id_terapeuta
      FROM sesiones s
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.id_sesion = p_id_sesion;
END;
$$;

-- Programa una sesion con el terapeuta del paciente: el paciente debe tener un caso activo,
-- la fecha debe ser futura y el terapeuta no puede tener otra sesion a la misma hora
CREATE PROCEDURE sp_insertasesion(
   IN p_id_paciente BIGINT,
   IN p_fecha_hora TIMESTAMP,
   IN p_duracion SMALLINT,
   IN p_modalidad VARCHAR(20),
   IN p_motivo VARCHAR(200)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_caso   BIGINT;
    v_numero INTEGER;
BEGIN
    SELECT id_asignacion INTO v_caso FROM asignaciones
     WHERE id_paciente = p_id_paciente AND estado = 'activa';

    IF v_caso IS NULL THEN
        RAISE EXCEPTION 'El paciente no tiene un terapeuta asignado';
    END IF;

    IF p_fecha_hora < CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'No se puede programar una sesión en el pasado';
    END IF;

    IF p_duracion < 15 OR p_duracion > 180 THEN
        RAISE EXCEPTION 'La duración debe estar entre 15 y 180 minutos';
    END IF;

    IF fn_hay_traslape(v_caso, p_fecha_hora, p_duracion, NULL) THEN
        RAISE EXCEPTION 'El terapeuta ya tiene otra sesión en ese horario';
    END IF;

    SELECT MAX(numero_sesion) INTO v_numero
      FROM sesiones WHERE id_asignacion = v_caso;

    IF v_numero IS NULL THEN
        v_numero := 0;
    END IF;

    INSERT INTO sesiones (id_asignacion, numero_sesion, fecha_hora, duracion_min, modalidad, motivo)
    VALUES (v_caso, v_numero + 1, p_fecha_hora, p_duracion, p_modalidad, p_motivo);
END;
$$;

-- Una sesion cerrada no se modifica
CREATE PROCEDURE sp_actualizasesion(
   IN p_id_sesion BIGINT,
   IN p_fecha_hora TIMESTAMP,
   IN p_duracion SMALLINT,
   IN p_modalidad VARCHAR(20),
   IN p_motivo VARCHAR(200)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado     VARCHAR(20);
    v_fecha      TIMESTAMP;
    v_asignacion BIGINT;
BEGIN
    SELECT estado, fecha_hora, id_asignacion INTO v_estado, v_fecha, v_asignacion
      FROM sesiones WHERE id_sesion = p_id_sesion;

    IF v_estado IS NULL THEN
        RAISE EXCEPTION 'No existe la sesión %', p_id_sesion;
    END IF;

    IF v_estado = 'cerrada' THEN
        RAISE EXCEPTION 'La sesión ya está cerrada y no se puede modificar';
    END IF;

    IF p_fecha_hora <> v_fecha AND p_fecha_hora < CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'No se puede mover una sesión al pasado';
    END IF;

    IF p_duracion < 15 OR p_duracion > 180 THEN
        RAISE EXCEPTION 'La duración debe estar entre 15 y 180 minutos';
    END IF;

    IF fn_hay_traslape(v_asignacion, p_fecha_hora, p_duracion, p_id_sesion) THEN
        RAISE EXCEPTION 'El terapeuta ya tiene otra sesión en ese horario';
    END IF;

    UPDATE sesiones SET
         fecha_hora = p_fecha_hora,
         duracion_min = p_duracion,
         modalidad = p_modalidad,
         motivo = p_motivo
     WHERE id_sesion = p_id_sesion;
END;
$$;

-- Confirmar, cerrar, marcar inasistencia o cancelar (la baja logica de una sesion).
-- Una sesion cerrada ya no cambia y una sesion que todavia no empieza no se puede cerrar.
CREATE PROCEDURE sp_cambiaestadosesion(
   IN p_id_sesion BIGINT,
   IN p_estado VARCHAR(20)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado     VARCHAR(20);
    v_fecha      TIMESTAMP;
    v_duracion   INTEGER;
    v_asignacion BIGINT;
BEGIN
    SELECT estado, fecha_hora, duracion_min, id_asignacion
      INTO v_estado, v_fecha, v_duracion, v_asignacion
      FROM sesiones WHERE id_sesion = p_id_sesion;

    IF v_estado IS NULL THEN
        RAISE EXCEPTION 'No existe la sesión %', p_id_sesion;
    END IF;

    IF v_estado = 'cerrada' THEN
        RAISE EXCEPTION 'La sesión ya está cerrada y no se puede modificar';
    END IF;

    IF p_estado IN ('cerrada', 'no_asistio', 'en_curso') AND v_fecha > CURRENT_TIMESTAMP + INTERVAL '30 minutes' THEN
        RAISE EXCEPTION 'La sesión todavía no empieza; solo puede quedar programada, confirmada o cancelada';
    END IF;

    -- Si una sesion cancelada (o no asistida) se vuelve a activar, su horario pudo haberse
    -- ocupado mientras tanto: se revisa el traslape igual que al programarla
    IF (v_estado = 'cancelada' OR v_estado = 'no_asistio')
       AND p_estado IN ('programada', 'confirmada', 'en_curso')
       AND fn_hay_traslape(v_asignacion, v_fecha, v_duracion, p_id_sesion) THEN
        RAISE EXCEPTION 'El terapeuta ya tiene otra sesión en ese horario';
    END IF;

    UPDATE sesiones SET estado = p_estado WHERE id_sesion = p_id_sesion;
END;
$$;
