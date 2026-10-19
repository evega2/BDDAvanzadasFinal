
-- =====================================================================
-- Funciones
-- =====================================================================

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

-- Un terapeuta solo puede ver a los pacientes con los que tiene un caso activo.
-- p_id_terapeuta NULL = administrador o recepcion: puede ver a todos.
CREATE OR REPLACE FUNCTION fn_puede_ver_paciente(p_id_terapeuta BIGINT, p_id_paciente BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_casos BIGINT;
BEGIN
    IF p_id_terapeuta IS NULL THEN
        RETURN true;
    END IF;

    SELECT COUNT(*) INTO v_casos
      FROM asignaciones
     WHERE id_paciente = p_id_paciente
       AND id_terapeuta = p_id_terapeuta
       AND estado = 'activa';

    RETURN v_casos > 0;
END;
$$;

-- A que paciente pertenece un objetivo, un acuerdo o una sesion. Flask las usa para
-- revisar los permisos con el paciente real y no con el id que llega en el formulario.
CREATE OR REPLACE FUNCTION fn_paciente_objetivo(p_id_objetivo BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_paciente BIGINT;
BEGIN
    SELECT a.id_paciente INTO v_paciente
      FROM objetivos o
      JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
     WHERE o.id_objetivo = p_id_objetivo;

    RETURN v_paciente;
END;
$$;

CREATE OR REPLACE FUNCTION fn_paciente_acuerdo(p_id_acuerdo BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_paciente BIGINT;
BEGIN
    SELECT a.id_paciente INTO v_paciente
      FROM acuerdos ac
      JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE ac.id_acuerdo = p_id_acuerdo;

    RETURN v_paciente;
END;
$$;

CREATE OR REPLACE FUNCTION fn_paciente_sesion(p_id_sesion BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_paciente BIGINT;
BEGIN
    SELECT a.id_paciente INTO v_paciente
      FROM sesiones s
      JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE s.id_sesion = p_id_sesion;

    RETURN v_paciente;
END;
$$;

CREATE OR REPLACE FUNCTION fn_paciente_asignacion(p_id_asignacion BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_paciente BIGINT;
BEGIN
    SELECT id_paciente INTO v_paciente
      FROM asignaciones
     WHERE id_asignacion = p_id_asignacion;

    RETURN v_paciente;
END;
$$;

CREATE OR REPLACE FUNCTION fn_paciente_plan(p_id_plan BIGINT)
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_paciente BIGINT;
BEGIN
    SELECT a.id_paciente INTO v_paciente
      FROM planes_terapeuticos pl
      JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
     WHERE pl.id_plan = p_id_plan;

    RETURN v_paciente;
END;
$$;

-- Un usuario puede seguir usando su sesion solo si su cuenta sigue activa.
-- Flask la revisa en cada pagina privada, asi que desactivar una cuenta corta el acceso de inmediato.
CREATE OR REPLACE FUNCTION fn_usuario_activo(p_id_usuario BIGINT)
RETURNS BOOLEAN
LANGUAGE plpgsql
AS $$
DECLARE
    v_activo BOOLEAN;
BEGIN
    SELECT activo INTO v_activo FROM usuarios WHERE id_usuario = p_id_usuario;

    IF v_activo IS NULL THEN
        RETURN false;
    END IF;

    RETURN v_activo;
END;
$$;

-- Dos sesiones del mismo terapeuta se traslapan si una empieza antes de que termine la otra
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
-- Usuarios e inicio de sesion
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

CREATE PROCEDURE sp_registraacceso(
   IN p_id_usuario BIGINT,
   IN p_operacion VARCHAR(10)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_detalle VARCHAR(50);
BEGIN
    IF p_operacion = 'LOGIN' THEN
        UPDATE usuarios SET ultimo_acceso = CURRENT_TIMESTAMP WHERE id_usuario = p_id_usuario;
        v_detalle := 'Inicio de sesión';
    ELSE
        v_detalle := 'Cierre de sesión';
    END IF;

    INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
    VALUES (p_id_usuario, 'usuarios', p_operacion, p_id_usuario, v_detalle);
END;
$$;

CREATE PROCEDURE sp_cambiacontrasena(
   IN p_usuario VARCHAR(50),
   IN p_hash VARCHAR(255)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_existe BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_existe FROM usuarios WHERE usuario = p_usuario;

    IF v_existe = 0 THEN
        RAISE EXCEPTION 'No existe el usuario %', p_usuario;
    END IF;

    UPDATE usuarios SET contrasena_hash = p_hash WHERE usuario = p_usuario;
END;
$$;

CREATE PROCEDURE sp_obtenerusuarios(
   OUT p_usuarios REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_usuarios := 'cursor_usuarios';

    OPEN p_usuarios FOR
      SELECT u.id_usuario, u.usuario,
             r.nombre, t.nombres || ' ' || t.apellidos,
             u.activo, to_char(u.ultimo_acceso, 'DD/MM/YYYY HH24:MI'),
             u.contrasena_hash <> '!'
      FROM usuarios u
      INNER JOIN roles r     ON r.id_rol = u.id_rol
      LEFT JOIN terapeutas t ON t.id_terapeuta = u.id_terapeuta
      ORDER BY r.id_rol, u.usuario;
END;
$$;

CREATE PROCEDURE sp_cuentausuarios(
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total FROM usuarios;
END;
$$;

CREATE PROCEDURE sp_cambiaestadousuario(
   IN p_id_usuario BIGINT,
   IN p_activo BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_terapeuta_estado VARCHAR(20);
BEGIN
    SELECT t.estado INTO v_terapeuta_estado
      FROM usuarios u
      INNER JOIN terapeutas t ON t.id_terapeuta = u.id_terapeuta
     WHERE u.id_usuario = p_id_usuario;

    IF p_activo AND v_terapeuta_estado = 'inactivo' THEN
        RAISE EXCEPTION 'El terapeuta de este usuario está dado de baja; reactívalo primero';
    END IF;

    UPDATE usuarios SET activo = p_activo WHERE id_usuario = p_id_usuario;
END;
$$;

CREATE PROCEDURE sp_obtenerbitacora(
   OUT p_bitacora REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_bitacora := 'cursor_bitacora';

    OPEN p_bitacora FOR
      SELECT b.id_bitacora, to_char(b.fecha, 'DD/MM/YYYY HH24:MI:SS'),
             u.usuario, b.tabla,
             b.operacion, b.id_registro, b.detalle,
             lower(b.operacion)
      FROM bitacora b
      LEFT JOIN usuarios u ON u.id_usuario = b.id_usuario
      ORDER BY b.fecha DESC, b.id_bitacora DESC
      LIMIT 200;
END;
$$;


-- =====================================================================
-- Pacientes
-- =====================================================================

-- p_id_terapeuta: NULL = todos; un id = solo sus pacientes con caso activo
-- p_busqueda: nombre, apellido o codigo (NULL = sin filtro)
-- p_estado: activo, inactivo o alta (NULL = todos)
CREATE PROCEDURE sp_obtenerpacientes(
   IN p_id_terapeuta BIGINT,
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
             COUNT(DISTINCT x.id_asignacion), e.texto,
             a.id_asignacion IS NOT NULL
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN asignaciones x ON x.id_paciente = p.id_paciente
      LEFT JOIN generos g      ON g.valor = p.genero
      INNER JOIN estados_paciente e ON e.valor = p.estado
      WHERE (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR p.estado = p_estado)
        AND (p_busqueda IS NULL
             OR p.nombres || ' ' || p.apellidos ILIKE '%' || p_busqueda || '%'
             OR p.codigo_paciente ILIKE '%' || p_busqueda || '%')
      GROUP BY p.id_paciente, t.nombres, t.apellidos, g.texto, e.texto, a.id_asignacion
      ORDER BY p.id_paciente;
END;
$$;

CREATE PROCEDURE sp_cuentapacientes(
   IN p_id_terapeuta BIGINT,
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_id_terapeuta IS NULL THEN
        SELECT COUNT(*) INTO p_total FROM pacientes;
    ELSE
        SELECT COUNT(*) INTO p_total FROM asignaciones
         WHERE id_terapeuta = p_id_terapeuta AND estado = 'activa';
    END IF;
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

-- Registra al paciente y su consentimiento en la misma transaccion.
-- Sin consentimiento de tratamiento no se registra.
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
   IN p_acepta_anonimo BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_paciente BIGINT;
    v_duplicado   VARCHAR(20);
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

    INSERT INTO pacientes (nombres, apellidos, fecha_nacimiento, genero, email, telefono,
                           direccion, contacto_emergencia, telefono_emergencia)
    VALUES (p_nombres, p_apellidos, p_fecha, p_genero, p_mail, p_tel,
            p_dir, p_contacto, p_tel_emergencia)
    RETURNING id_paciente INTO v_id_paciente;

    INSERT INTO consentimientos (id_paciente, acepta_tratamiento, acepta_uso_anonimizado)
    VALUES (v_id_paciente, p_acepta_tratamiento, p_acepta_anonimo);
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
DECLARE
    v_casos BIGINT;
BEGIN
    IF p_fecha_nacimiento > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de nacimiento no puede ser futura';
    END IF;

    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE id_paciente = p_id_paciente AND estado = 'activa';

    IF p_estado <> 'activo' AND v_casos > 0 THEN
        RAISE EXCEPTION 'El paciente tiene un caso activo; ciérralo antes de cambiar su estado';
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
         telefono_emergencia = p_tel_emergencia,
         estado = p_estado
     WHERE id_paciente = p_id_paciente;
END;
$$;

-- Baja logica: el expediente se conserva y el paciente queda inactivo
CREATE PROCEDURE sp_bajapaciente(
  IN p_id_paciente BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
  v_estado VARCHAR(20);
  v_casos  BIGINT;
BEGIN
  SELECT estado INTO v_estado FROM pacientes WHERE id_paciente = p_id_paciente;

  IF v_estado IS NULL THEN
    RAISE EXCEPTION 'No existe el paciente %', p_id_paciente;
  END IF;

  IF v_estado = 'inactivo' THEN
    RAISE EXCEPTION 'El paciente ya está dado de baja';
  END IF;

  SELECT COUNT(*) INTO v_casos FROM asignaciones
   WHERE id_paciente = p_id_paciente AND estado = 'activa';

  IF v_casos > 0 THEN
    RAISE EXCEPTION 'El paciente tiene un caso activo; ciérralo antes de darlo de baja';
  END IF;

  UPDATE pacientes SET estado = 'inactivo' WHERE id_paciente = p_id_paciente;
END;
$$;

CREATE PROCEDURE sp_reactivapaciente(
  IN p_id_paciente BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
  UPDATE pacientes SET estado = 'activo'
   WHERE id_paciente = p_id_paciente AND estado <> 'activo';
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
      INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
     WHERE a.id_paciente = p_id_paciente AND a.estado = 'activa';

    SELECT COUNT(*) INTO v_total
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente;

    SELECT COUNT(*) INTO v_asistidas
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cerrada';

    SELECT COUNT(*) INTO v_faltas
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'no_asistio';

    SELECT COUNT(*) INTO v_canceladas
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cancelada';

    SELECT to_char(MAX(s.fecha_hora), 'DD/MM/YYYY') INTO v_ultima
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND s.estado = 'cerrada';

    SELECT to_char(MIN(s.fecha_hora), 'DD/MM HH24:MI') INTO v_proxima
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente
       AND s.fecha_hora > CURRENT_TIMESTAMP
       AND s.estado IN ('programada', 'confirmada');

    SELECT COUNT(*) INTO v_objetivos
      FROM objetivos o
      INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
     WHERE a.id_paciente = p_id_paciente AND pl.estado = 'vigente';

    SELECT COUNT(*) INTO v_acuerdos
      FROM acuerdos ac
      INNER JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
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
      INNER JOIN estados_paciente e ON e.valor = p.estado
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
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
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
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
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
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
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
      INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
      INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
      WHERE a.id_paciente = p_id_paciente
        AND pl.estado = 'vigente'
      ORDER BY o.id_objetivo;
END;
$$;


-- =====================================================================
-- Terapeutas
-- =====================================================================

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
      INNER JOIN areas ar      ON ar.id_area = t.id_area
      LEFT JOIN asignaciones a ON a.id_terapeuta = t.id_terapeuta AND a.estado = 'activa'
      INNER JOIN estados_terapeuta e ON e.valor = t.estado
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

CREATE PROCEDURE sp_obtenerterapeuta(
   IN p_id_terapeuta BIGINT,
   OUT p_terapeuta REFCURSOR
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_casos    BIGINT;
    v_sesiones BIGINT;
BEGIN
    p_terapeuta := 'cursor_terapeuta';

    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE id_terapeuta = p_id_terapeuta AND estado = 'activa';

    SELECT COUNT(*) INTO v_sesiones
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_terapeuta = p_id_terapeuta AND s.estado = 'cerrada';

    OPEN p_terapeuta FOR
      SELECT t.id_terapeuta, t.nombres,
             t.apellidos, t.cedula_profesional,
             t.email, t.telefono,
             t.id_area, ar.nombre,
             t.estado, e.texto,
             to_char(t.fecha_registro, 'DD/MM/YYYY'),
             v_casos, v_sesiones,
             u.usuario
      FROM terapeutas t
      INNER JOIN areas ar     ON ar.id_area = t.id_area
      INNER JOIN estados_terapeuta e ON e.valor = t.estado
      LEFT JOIN usuarios u    ON u.id_terapeuta = t.id_terapeuta
      WHERE t.id_terapeuta = p_id_terapeuta;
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

-- Registra al terapeuta y, si se envia un usuario, su cuenta de acceso (misma transaccion)
CREATE PROCEDURE sp_insertaterapeuta(
   IN p_nombres VARCHAR(100),
   IN p_apellidos VARCHAR(100),
   IN p_cedula VARCHAR(50),
   IN p_mail VARCHAR(150),
   IN p_tel VARCHAR(30),
   IN p_area BIGINT,
   IN p_usuario VARCHAR(50),
   IN p_hash VARCHAR(255)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_terapeuta BIGINT;
    v_id_rol       BIGINT;
BEGIN
    INSERT INTO terapeutas (nombres, apellidos, cedula_profesional, email, telefono, id_area)
    VALUES (p_nombres, p_apellidos, p_cedula, p_mail, p_tel, p_area)
    RETURNING id_terapeuta INTO v_id_terapeuta;

    IF p_usuario IS NOT NULL THEN
        SELECT id_rol INTO v_id_rol FROM roles WHERE nombre = 'terapeuta';

        INSERT INTO usuarios (usuario, contrasena_hash, id_rol, id_terapeuta)
        VALUES (p_usuario, p_hash, v_id_rol, v_id_terapeuta);
    END IF;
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
BEGIN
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

-- Baja logica: no se permite si todavia lleva casos activos
CREATE PROCEDURE sp_bajaterapeuta(
   IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_casos BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE id_terapeuta = p_id_terapeuta AND estado = 'activa';

    IF v_casos > 0 THEN
        RAISE EXCEPTION 'El terapeuta tiene % casos activos; ciérralos o reasígnalos antes de darlo de baja', v_casos;
    END IF;

    UPDATE terapeutas SET estado = 'inactivo' WHERE id_terapeuta = p_id_terapeuta;
    UPDATE usuarios SET activo = false WHERE id_terapeuta = p_id_terapeuta;
END;
$$;

CREATE PROCEDURE sp_reactivaterapeuta(
   IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    UPDATE terapeutas SET estado = 'activo' WHERE id_terapeuta = p_id_terapeuta;
    UPDATE usuarios SET activo = true WHERE id_terapeuta = p_id_terapeuta;
END;
$$;

-- Casos activos de un terapeuta, para su ficha
CREATE PROCEDURE sp_casosterapeuta(
   IN p_id_terapeuta BIGINT,
   OUT p_casos REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_casos := 'cursor_casosterapeuta';

    OPEN p_casos FOR
      SELECT p.id_paciente, p.codigo_paciente,
             p.nombres || ' ' || p.apellidos,
             to_char(a.fecha_inicio, 'DD/MM/YYYY'), a.motivo,
             COUNT(s.id_sesion),
             to_char(MAX(s.fecha_hora), 'DD/MM/YYYY')
      FROM asignaciones a
      INNER JOIN pacientes p ON p.id_paciente = a.id_paciente
      LEFT JOIN sesiones s   ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
      WHERE a.id_terapeuta = p_id_terapeuta
        AND a.estado = 'activa'
      GROUP BY p.id_paciente, a.fecha_inicio, a.motivo
      ORDER BY a.fecha_inicio DESC;
END;
$$;


-- =====================================================================
-- Casos (asignaciones terapeuta-paciente)
-- =====================================================================

CREATE PROCEDURE sp_casosactivos(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN estados_asignacion e ON e.valor = a.estado
      WHERE a.estado = 'activa'
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
      ORDER BY a.fecha_inicio DESC, a.id_asignacion;
END;
$$;

CREATE PROCEDURE sp_casoscerrados(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN estados_asignacion e ON e.valor = a.estado
      WHERE a.estado <> 'activa'
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
      ORDER BY a.estado, a.fecha_inicio DESC, a.id_asignacion;
END;
$$;

CREATE PROCEDURE sp_cuentacasos(
   IN p_id_terapeuta BIGINT,
   OUT p_activos BIGINT,
   OUT p_cerrados BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_activos FROM asignaciones
     WHERE estado = 'activa' AND (p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta);
    SELECT COUNT(*) INTO p_cerrados FROM asignaciones
     WHERE estado <> 'activa' AND (p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta);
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
      INNER JOIN areas ar ON ar.id_area = t.id_area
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
DECLARE
    v_paciente  VARCHAR(20);
    v_terapeuta VARCHAR(20);
    v_casos     BIGINT;
BEGIN
    SELECT estado INTO v_paciente FROM pacientes WHERE id_paciente = p_id_paciente;
    SELECT estado INTO v_terapeuta FROM terapeutas WHERE id_terapeuta = p_id_terapeuta;

    IF v_paciente IS NULL OR v_paciente <> 'activo' THEN
        RAISE EXCEPTION 'Solo se puede abrir un caso para un paciente activo';
    END IF;

    IF v_terapeuta IS NULL OR v_terapeuta <> 'activo' THEN
        RAISE EXCEPTION 'El terapeuta elegido no está activo';
    END IF;

    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE id_paciente = p_id_paciente AND estado = 'activa';

    IF v_casos > 0 THEN
        RAISE EXCEPTION 'El paciente ya tiene un caso activo';
    END IF;

    INSERT INTO asignaciones (id_paciente, id_terapeuta, motivo)
    VALUES (p_id_paciente, p_id_terapeuta, p_motivo);
END;
$$;

-- Cierra el caso, cierra su plan y cancela sus sesiones futuras.
-- Las sesiones canceladas quedan en historial_estados_sesion con el usuario que cerro el caso.
CREATE PROCEDURE sp_finalizaasignacion(
   IN p_id_asignacion BIGINT,
   IN p_id_usuario BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM asignaciones WHERE id_asignacion = p_id_asignacion;

    IF v_estado IS NULL OR v_estado <> 'activa' THEN
        RAISE EXCEPTION 'El caso ya está cerrado';
    END IF;

    UPDATE asignaciones SET
         estado = 'finalizada',
         fecha_fin = CURRENT_DATE
     WHERE id_asignacion = p_id_asignacion;

    UPDATE planes_terapeuticos SET
         estado = 'cerrado'
     WHERE id_asignacion = p_id_asignacion
       AND estado = 'vigente';

    -- Primero se anota en el historial cada sesion que se va a cancelar (con su estado actual)
    INSERT INTO historial_estados_sesion (id_sesion, estado_anterior, estado_nuevo, id_usuario)
    SELECT id_sesion, estado, 'cancelada', p_id_usuario
      FROM sesiones
     WHERE id_asignacion = p_id_asignacion
       AND fecha_hora > CURRENT_TIMESTAMP
       AND estado IN ('programada', 'confirmada');

    UPDATE sesiones SET
         estado = 'cancelada'
     WHERE id_asignacion = p_id_asignacion
       AND fecha_hora > CURRENT_TIMESTAMP
       AND estado IN ('programada', 'confirmada');
END;
$$;

CREATE PROCEDURE sp_asignacionesactivas(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      WHERE a.estado = 'activa'
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
      ORDER BY p.codigo_paciente;
END;
$$;


-- =====================================================================
-- Planes terapeuticos y objetivos
-- =====================================================================

CREATE PROCEDURE sp_obtenerplanes(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
      INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN estados_plan e ON e.valor = pl.estado
      LEFT JOIN objetivos o     ON o.id_plan = pl.id_plan
      WHERE p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta
      GROUP BY pl.id_plan, p.codigo_paciente, p.nombres, p.apellidos,
               t.nombres, t.apellidos, p.id_paciente, e.texto
      ORDER BY pl.estado DESC, pl.fecha_revision, pl.id_plan;
END;
$$;

CREATE PROCEDURE sp_cuentaplanesvigentes(
   IN p_id_terapeuta BIGINT,
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total
      FROM planes_terapeuticos pl
      INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
     WHERE pl.estado = 'vigente'
       AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta);
END;
$$;

CREATE PROCEDURE sp_asignacionessinplan(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN planes_terapeuticos pl ON pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente'
      WHERE a.estado = 'activa'
        AND pl.id_plan IS NULL
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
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
DECLARE
    v_estado  VARCHAR(20);
    v_planes  BIGINT;
BEGIN
    SELECT estado INTO v_estado FROM asignaciones WHERE id_asignacion = p_id_asignacion;

    IF v_estado IS NULL OR v_estado <> 'activa' THEN
        RAISE EXCEPTION 'Solo se puede crear un plan para un caso activo';
    END IF;

    IF p_fecha_revision < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de revisión no puede estar en el pasado';
    END IF;

    SELECT COUNT(*) INTO v_planes FROM planes_terapeuticos
     WHERE id_asignacion = p_id_asignacion AND estado = 'vigente';

    IF v_planes > 0 THEN
        RAISE EXCEPTION 'Este caso ya tiene un plan vigente';
    END IF;

    INSERT INTO planes_terapeuticos (id_asignacion, objetivo_general, enfoque, fecha_revision)
    VALUES (p_id_asignacion, p_objetivo_general, p_enfoque, p_fecha_revision);
END;
$$;

CREATE PROCEDURE sp_planesvigentes(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
      INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
      WHERE pl.estado = 'vigente'
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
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
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM planes_terapeuticos WHERE id_plan = p_id_plan;

    IF v_estado IS NULL OR v_estado <> 'vigente' THEN
        RAISE EXCEPTION 'Solo se pueden agregar objetivos a un plan vigente';
    END IF;

    IF p_meta = p_inicial THEN
        RAISE EXCEPTION 'La meta debe ser distinta del valor inicial';
    END IF;

    IF p_fecha_objetivo < CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha objetivo no puede estar en el pasado';
    END IF;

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
    v_estado  VARCHAR(20);
    v_plan    VARCHAR(20);
    v_pct     NUMERIC;
BEGIN
    SELECT o.valor_inicial, o.valor_meta, o.estado, pl.estado
      INTO v_inicial, v_meta, v_estado, v_plan
      FROM objetivos o
      INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
     WHERE o.id_objetivo = p_id_objetivo;

    IF v_plan IS NULL OR v_plan <> 'vigente' THEN
        RAISE EXCEPTION 'El plan de este objetivo ya no está vigente';
    END IF;

    IF v_estado IN ('logrado', 'descartado') THEN
        RAISE EXCEPTION 'El objetivo ya está %; no admite nuevas mediciones', v_estado;
    END IF;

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


-- =====================================================================
-- Agenda y sesiones
-- p_id_terapeuta: NULL = todos.  p_estado: NULL = todos los estados.
-- =====================================================================

-- Agenda: dias con sesiones de hoy en adelante
CREATE PROCEDURE sp_diasproximos(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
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
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      INNER JOIN dias_semana d  ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR s.estado = p_estado)
      ORDER BY s.fecha_hora::DATE;
END;
$$;

CREATE PROCEDURE sp_agendaproximas(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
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
             s.fecha_hora::DATE, e.texto,
             s.fecha_hora <= CURRENT_TIMESTAMP + INTERVAL '30 minutes'
      FROM sesiones s
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.fecha_hora >= CURRENT_DATE
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR s.estado = p_estado)
      ORDER BY s.fecha_hora, s.id_sesion;
END;
$$;

CREATE PROCEDURE sp_cuentaagenda(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
   OUT p_total BIGINT
)
LANGUAGE plpgsql
AS $$
BEGIN
    SELECT COUNT(*) INTO p_total
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE s.fecha_hora >= CURRENT_DATE
       AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
       AND (p_estado IS NULL OR s.estado = p_estado);
END;
$$;

-- Agenda: dias con sesiones de los ultimos 14 dias, del mas reciente al mas antiguo
CREATE PROCEDURE sp_diaspasados(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
   OUT p_dias REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_dias := 'cursor_diaspasados';

    OPEN p_dias FOR
      SELECT DISTINCT s.fecha_hora::DATE, d.nombre, to_char(s.fecha_hora, 'DD/MM/YYYY')
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      INNER JOIN dias_semana d  ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE - 14
        AND s.fecha_hora < CURRENT_DATE
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR s.estado = p_estado)
      ORDER BY s.fecha_hora::DATE DESC;
END;
$$;

CREATE PROCEDURE sp_agendapasadas(
   IN p_id_terapeuta BIGINT,
   IN p_estado VARCHAR(20),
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
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
      WHERE s.fecha_hora >= CURRENT_DATE - 14
        AND s.fecha_hora < CURRENT_DATE
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
        AND (p_estado IS NULL OR s.estado = p_estado)
      ORDER BY s.fecha_hora, s.id_sesion;
END;
$$;

-- Las primeras 8 sesiones de los proximos 7 dias, para la pagina de inicio
CREATE PROCEDURE sp_proximassesiones(
   IN p_id_terapeuta BIGINT,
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
      INNER JOIN asignaciones a   ON a.id_asignacion = s.id_asignacion
      INNER JOIN pacientes p      ON p.id_paciente = a.id_paciente
      INNER JOIN terapeutas t     ON t.id_terapeuta = a.id_terapeuta
      INNER JOIN modalidades m    ON m.valor = s.modalidad
      INNER JOIN estados_sesion e ON e.valor = s.estado
      INNER JOIN dias_semana d    ON d.numero = EXTRACT(ISODOW FROM s.fecha_hora)
      WHERE s.fecha_hora >= CURRENT_DATE
        AND s.fecha_hora < CURRENT_DATE + 7
        AND s.estado IN ('programada', 'confirmada', 'en_curso')
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
      ORDER BY s.fecha_hora, s.id_sesion
      LIMIT 8;
END;
$$;

CREATE PROCEDURE sp_obtenermodalidades(
   OUT p_modalidades REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_modalidades := 'cursor_modalidades';

    OPEN p_modalidades FOR
      SELECT valor, texto FROM modalidades ORDER BY texto;
END;
$$;

CREATE PROCEDURE sp_obtenerestadossesion(
   OUT p_estados REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_estados := 'cursor_estadossesion';

    OPEN p_estados FOR
      SELECT valor, texto FROM estados_sesion ORDER BY texto;
END;
$$;

-- Programa una sesion: el caso debe estar activo, la fecha en el futuro y
-- el terapeuta no puede tener otra sesion a la misma hora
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
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM asignaciones WHERE id_asignacion = p_id_asignacion;

    IF v_estado IS NULL OR v_estado <> 'activa' THEN
        RAISE EXCEPTION 'Solo se pueden programar sesiones de un caso activo';
    END IF;

    IF p_fecha_hora < CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'No se puede programar una sesión en el pasado';
    END IF;

    IF fn_hay_traslape(p_id_asignacion, p_fecha_hora, p_duracion, NULL) THEN
        RAISE EXCEPTION 'El terapeuta ya tiene otra sesión en ese horario';
    END IF;

    SELECT MAX(numero_sesion) INTO v_numero
      FROM sesiones WHERE id_asignacion = p_id_asignacion;

    IF v_numero IS NULL THEN
        v_numero := 0;
    END IF;

    INSERT INTO sesiones (id_asignacion, numero_sesion, fecha_hora, duracion_min, modalidad, motivo)
    VALUES (p_id_asignacion, v_numero + 1, p_fecha_hora, p_duracion, p_modalidad, p_motivo);
END;
$$;

-- Una sesion cerrada no se modifica y una sesion que todavia no empieza no se puede cerrar.
-- Cada cambio de estado queda en historial_estados_sesion con el usuario que lo hizo.
CREATE PROCEDURE sp_actualizaestadosesion(
   IN p_id_sesion BIGINT,
   IN p_estado VARCHAR(20),
   IN p_id_usuario BIGINT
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

    -- La condicion estado <> 'cerrada' se vuelve a revisar al momento de actualizar:
    -- si otro usuario cerro la sesion mientras tanto, no se cambia nada
    UPDATE sesiones SET estado = p_estado
     WHERE id_sesion = p_id_sesion
       AND estado <> 'cerrada';

    IF NOT FOUND THEN
        RAISE EXCEPTION 'La sesión ya está cerrada y no se puede modificar';
    END IF;

    IF v_estado <> p_estado THEN
        INSERT INTO historial_estados_sesion (id_sesion, estado_anterior, estado_nuevo, id_usuario)
        VALUES (p_id_sesion, v_estado, p_estado, p_id_usuario);
    END IF;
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
             s.motivo, s.observaciones, s.proxima_accion,
             s.estado, e.texto, s.estado <> 'cerrada',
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

CREATE PROCEDURE sp_actualizasesion(
   IN p_id_sesion BIGINT,
   IN p_fecha_hora TIMESTAMP,
   IN p_duracion SMALLINT,
   IN p_modalidad VARCHAR(20),
   IN p_motivo VARCHAR(200),
   IN p_observaciones TEXT,
   IN p_proxima VARCHAR(300)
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

    IF v_estado = 'cerrada' THEN
        RAISE EXCEPTION 'La sesión ya está cerrada y no se puede modificar';
    END IF;

    IF p_fecha_hora <> v_fecha AND p_fecha_hora < CURRENT_TIMESTAMP THEN
        RAISE EXCEPTION 'No se puede mover una sesión al pasado';
    END IF;

    IF fn_hay_traslape(v_asignacion, p_fecha_hora, p_duracion, p_id_sesion) THEN
        RAISE EXCEPTION 'El terapeuta ya tiene otra sesión en ese horario';
    END IF;

    UPDATE sesiones SET
         fecha_hora = p_fecha_hora,
         duracion_min = p_duracion,
         modalidad = p_modalidad,
         motivo = p_motivo,
         observaciones = p_observaciones,
         proxima_accion = p_proxima
     WHERE id_sesion = p_id_sesion
       AND estado <> 'cerrada';

    -- Si otro usuario cerro la sesion mientras tanto, el UPDATE no encontro la fila
    IF NOT FOUND THEN
        RAISE EXCEPTION 'La sesión ya está cerrada y no se puede modificar';
    END IF;
END;
$$;

CREATE PROCEDURE sp_historialsesion(
   IN p_id_sesion BIGINT,
   OUT p_historial REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_historial := 'cursor_historial';

    OPEN p_historial FOR
      SELECT to_char(h.fecha, 'DD/MM/YYYY HH24:MI'),
             ea.texto, en.texto, u.usuario
      FROM historial_estados_sesion h
      INNER JOIN estados_sesion ea ON ea.valor = h.estado_anterior
      INNER JOIN estados_sesion en ON en.valor = h.estado_nuevo
      LEFT JOIN usuarios u         ON u.id_usuario = h.id_usuario
      WHERE h.id_sesion = p_id_sesion
      ORDER BY h.fecha DESC, h.id_historial DESC;
END;
$$;

-- Objetivos del plan vigente del caso de la sesion, para ligarles una actividad
CREATE PROCEDURE sp_objetivossesion(
   IN p_id_sesion BIGINT,
   OUT p_objetivos REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_objetivos := 'cursor_objetivossesion';

    OPEN p_objetivos FOR
      SELECT o.id_objetivo, o.descripcion
      FROM sesiones s
      INNER JOIN planes_terapeuticos pl ON pl.id_asignacion = s.id_asignacion
      INNER JOIN objetivos o            ON o.id_plan = pl.id_plan
      WHERE s.id_sesion = p_id_sesion
        AND pl.estado = 'vigente'
      ORDER BY o.id_objetivo;
END;
$$;

CREATE PROCEDURE sp_actividadessesion(
   IN p_id_sesion BIGINT,
   OUT p_actividades REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_actividades := 'cursor_actividades';

    OPEN p_actividades FOR
      SELECT ac.id_actividad, ac.descripcion, o.descripcion
      FROM actividades_sesion ac
      LEFT JOIN objetivos o ON o.id_objetivo = ac.id_objetivo
      WHERE ac.id_sesion = p_id_sesion
      ORDER BY ac.id_actividad;
END;
$$;

-- El objetivo (si se elige) debe ser del plan del mismo caso que la sesion
CREATE PROCEDURE sp_insertaactividad(
   IN p_id_sesion BIGINT,
   IN p_id_objetivo BIGINT,
   IN p_descripcion VARCHAR(300)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado        VARCHAR(20);
    v_asignacion    BIGINT;
    v_caso_objetivo BIGINT;
BEGIN
    SELECT estado, id_asignacion INTO v_estado, v_asignacion FROM sesiones WHERE id_sesion = p_id_sesion;

    IF v_estado = 'cancelada' OR v_estado = 'no_asistio' THEN
        RAISE EXCEPTION 'No se registran actividades en una sesión cancelada o a la que no asistió el paciente';
    END IF;

    IF p_id_objetivo IS NOT NULL THEN
        SELECT pl.id_asignacion INTO v_caso_objetivo
          FROM objetivos o
          INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
         WHERE o.id_objetivo = p_id_objetivo;

        IF v_caso_objetivo IS NULL OR v_caso_objetivo <> v_asignacion THEN
            RAISE EXCEPTION 'El objetivo elegido no es del plan de este paciente';
        END IF;
    END IF;

    INSERT INTO actividades_sesion (id_sesion, id_objetivo, descripcion)
    VALUES (p_id_sesion, p_id_objetivo, p_descripcion);
END;
$$;


-- =====================================================================
-- Acuerdos
-- =====================================================================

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
      INNER JOIN sesiones s     ON s.id_sesion = ac.id_sesion
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
      INNER JOIN estados_acuerdo e ON e.valor = ac.estado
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
DECLARE
    v_estado VARCHAR(20);
    v_fecha  DATE;
BEGIN
    SELECT estado, fecha_hora::DATE INTO v_estado, v_fecha FROM sesiones WHERE id_sesion = p_id_sesion;

    IF v_estado IS NULL OR v_estado <> 'cerrada' THEN
        RAISE EXCEPTION 'Los acuerdos se registran en una sesión cerrada';
    END IF;

    IF p_fecha_limite < v_fecha THEN
        RAISE EXCEPTION 'La fecha límite no puede ser anterior a la sesión';
    END IF;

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
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM acuerdos WHERE id_acuerdo = p_id_acuerdo;

    IF v_estado IS NULL OR v_estado <> 'pendiente' THEN
        RAISE EXCEPTION 'El acuerdo ya está %', v_estado;
    END IF;

    UPDATE acuerdos SET estado = p_estado WHERE id_acuerdo = p_id_acuerdo;
END;
$$;


-- =====================================================================
-- Pendientes: una vista por tipo, y un SP que lee cada vista
-- =====================================================================
CREATE VIEW v_pend_sesiones AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Sesión ' || s.numero_sesion || ' (' || e.texto || ')' AS detalle,
         s.fecha_hora::DATE AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta, s.id_sesion
  FROM sesiones s
  INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  INNER JOIN estados_sesion e ON e.valor = s.estado
  WHERE a.estado = 'activa'
    AND s.fecha_hora < CURRENT_DATE
    AND s.estado IN ('programada', 'confirmada', 'en_curso');

CREATE VIEW v_pend_sinsesion AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         CURRENT_DATE - MAX(s.fecha_hora)::DATE AS dias,
         MAX(s.fecha_hora)::DATE AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta
  FROM asignaciones a
  INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN sesiones s    ON s.id_asignacion = a.id_asignacion AND s.estado = 'cerrada'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 30
  GROUP BY p.codigo_paciente, t.nombres, t.apellidos, p.id_paciente, p.nombres, p.apellidos, t.id_terapeuta
  HAVING MAX(s.fecha_hora) IS NULL OR MAX(s.fecha_hora) < CURRENT_DATE - 30;

CREATE VIEW v_pend_acuerdos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         ac.descripcion AS detalle,
         ac.fecha_limite AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta
  FROM acuerdos ac
  INNER JOIN sesiones s     ON s.id_sesion = ac.id_sesion
  INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE a.estado = 'activa'
    AND ac.estado = 'pendiente'
    AND ac.fecha_limite < CURRENT_DATE;

CREATE VIEW v_pend_sinplan AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Asignado desde ' || to_char(a.fecha_inicio, 'DD/MM/YYYY') AS detalle,
         a.fecha_inicio AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta
  FROM asignaciones a
  INNER JOIN pacientes p  ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t ON t.id_terapeuta = a.id_terapeuta
  LEFT JOIN planes_terapeuticos pl ON pl.id_asignacion = a.id_asignacion AND pl.estado = 'vigente'
  WHERE a.estado = 'activa'
    AND a.fecha_inicio < CURRENT_DATE - 14
    AND pl.id_plan IS NULL;

CREATE VIEW v_pend_planes AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         'Revisión programada para ' || to_char(pl.fecha_revision, 'DD/MM/YYYY') AS detalle,
         pl.fecha_revision AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta
  FROM planes_terapeuticos pl
  INNER JOIN asignaciones a ON a.id_asignacion = pl.id_asignacion
  INNER JOIN pacientes p    ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND pl.fecha_revision < CURRENT_DATE;

CREATE VIEW v_pend_objetivos AS
  SELECT p.codigo_paciente,
         t.nombres || ' ' || t.apellidos AS terapeuta,
         o.descripcion || ' (' ||
           fn_porcentaje_avance(o.valor_inicial, o.valor_meta, o.valor_actual) || ' %)' AS detalle,
         o.fecha_objetivo AS fecha, p.id_paciente,
         p.nombres || ' ' || p.apellidos AS paciente,
         t.id_terapeuta
  FROM objetivos o
  INNER JOIN planes_terapeuticos pl ON pl.id_plan = o.id_plan
  INNER JOIN asignaciones a         ON a.id_asignacion = pl.id_asignacion
  INNER JOIN pacientes p            ON p.id_paciente = a.id_paciente
  INNER JOIN terapeutas t           ON t.id_terapeuta = a.id_terapeuta
  WHERE pl.estado = 'vigente'
    AND o.fecha_objetivo < CURRENT_DATE
    AND o.estado IN ('pendiente', 'en_progreso');

CREATE PROCEDURE sp_pendsesiones(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsesiones';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente, id_sesion
      FROM v_pend_sesiones
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendsinsesion(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsinsesion';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, dias, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_sinsesion
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente;
END;
$$;

CREATE PROCEDURE sp_pendacuerdos(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendacuerdos';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_acuerdos
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendsinplan(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendsinplan';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_sinplan
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendplanes(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendplanes';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_planes
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

CREATE PROCEDURE sp_pendobjetivos(
   IN p_id_terapeuta BIGINT,
   OUT p_pendientes REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_pendientes := 'cursor_pendobjetivos';

    OPEN p_pendientes FOR
      SELECT codigo_paciente, terapeuta, detalle, to_char(fecha, 'DD/MM/YYYY'), id_paciente, paciente
      FROM v_pend_objetivos
      WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta
      ORDER BY fecha, id_paciente, detalle;
END;
$$;

-- Indicadores de la pagina de inicio y cuantos pendientes hay de cada tipo
-- p_clinico: false para recepcion, que no ve acuerdos ni objetivos (informacion clinica)
CREATE PROCEDURE sp_resumeninicio(
   IN p_id_terapeuta BIGINT,
   IN p_clinico BOOLEAN,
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

    SELECT COUNT(*) INTO v_pacientes
      FROM pacientes p
     WHERE p.estado = 'activo'
       AND fn_puede_ver_paciente(p_id_terapeuta, p.id_paciente);

    SELECT COUNT(*) INTO v_casos FROM asignaciones
     WHERE estado = 'activa' AND (p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta);

    SELECT COUNT(*) INTO v_hoy
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE s.fecha_hora::DATE = CURRENT_DATE
       AND s.estado IN ('programada', 'confirmada', 'en_curso')
       AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta);

    SELECT COUNT(*) INTO v_semana
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE s.fecha_hora >= CURRENT_DATE AND s.fecha_hora < CURRENT_DATE + 7
       AND s.estado IN ('programada', 'confirmada', 'en_curso')
       AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta);

    SELECT ROUND(AVG(fn_adherencia(id_paciente)), 1) INTO v_adherencia
      FROM asignaciones
     WHERE estado = 'activa' AND (p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta);

    SELECT COUNT(*) INTO v_sinasignar
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
     WHERE p.estado = 'activo'
       AND a.id_asignacion IS NULL;

    -- Fecha de hoy en texto, por ejemplo: Lunes 19 de octubre de 2026
    SELECT nombre INTO v_dia FROM dias_semana WHERE numero = EXTRACT(ISODOW FROM CURRENT_DATE);
    SELECT nombre INTO v_mes FROM meses WHERE numero = EXTRACT(MONTH FROM CURRENT_DATE);

    SELECT COUNT(*) INTO v_sesiones  FROM v_pend_sesiones  WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;
    SELECT COUNT(*) INTO v_sinsesion FROM v_pend_sinsesion WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;
    SELECT COUNT(*) INTO v_acuerdos  FROM v_pend_acuerdos  WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;
    SELECT COUNT(*) INTO v_sinplan   FROM v_pend_sinplan   WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;
    SELECT COUNT(*) INTO v_planes    FROM v_pend_planes    WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;
    SELECT COUNT(*) INTO v_objetivos FROM v_pend_objetivos WHERE p_id_terapeuta IS NULL OR id_terapeuta = p_id_terapeuta;

    IF NOT p_clinico THEN
        v_acuerdos := 0;
        v_objetivos := 0;
    END IF;

    OPEN p_resumen FOR
      SELECT v_pacientes, v_casos, v_hoy, v_semana, v_adherencia, v_sinasignar,
             v_dia || ' ' || EXTRACT(DAY FROM CURRENT_DATE)::INTEGER || ' de ' || v_mes
                   || ' de ' || EXTRACT(YEAR FROM CURRENT_DATE)::INTEGER,
             v_sesiones + v_sinsesion + v_acuerdos + v_sinplan + v_planes + v_objetivos,
             v_sesiones, v_sinsesion, v_acuerdos, v_sinplan, v_planes, v_objetivos,
             v_semana - 8;
END;
$$;
