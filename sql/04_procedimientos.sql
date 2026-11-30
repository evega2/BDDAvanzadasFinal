-- Funciones: solo consultan y regresan un valor, por eso son funciones y no procedimientos

-- Porcentaje de avance de un objetivo:
--   (valor actual - valor inicial) / (meta - valor inicial) * 100
-- Sirve igual si la meta es bajar un indicador: arriba y abajo quedan negativos y el
-- resultado sale positivo. Se limita a 0..100 y si aun no hay valor actual el avance es 0.
-- La meta nunca es igual al valor inicial (chk_objetivos_meta), asi que no se divide entre cero.
CREATE FUNCTION fn_porcentaje_avance(
   p_valor_inicial NUMERIC,
   p_valor_actual NUMERIC,
   p_valor_meta NUMERIC
)
RETURNS NUMERIC
LANGUAGE sql
AS $$
    SELECT CASE
             WHEN p_valor_actual IS NULL THEN 0
             ELSE LEAST(100, GREATEST(0,
                    ROUND((p_valor_actual - p_valor_inicial) / (p_valor_meta - p_valor_inicial) * 100, 1)))
           END;
$$;

-- Adherencia de un paciente: sesiones asistidas (cerradas) entre sesiones programadas que ya
-- pasaron (sin contar las canceladas), por 100. NULL si todavia no tiene sesiones pasadas.
CREATE FUNCTION fn_adherencia(
   p_id_paciente BIGINT
)
RETURNS NUMERIC
LANGUAGE sql
AS $$
    SELECT CASE
             WHEN COUNT(*) = 0 THEN NULL
             ELSE ROUND(SUM(CASE WHEN s.estado = 'cerrada' THEN 1 ELSE 0 END) * 100.0 / COUNT(*), 1)
           END
      FROM sesiones s
      INNER JOIN asignaciones a ON a.id_asignacion = s.id_asignacion
     WHERE a.id_paciente = p_id_paciente
       AND s.fecha_hora <= CURRENT_TIMESTAMP
       AND s.estado <> 'cancelada';
$$;

-- Un terapeuta solo puede ver a los pacientes que tiene asignados (caso activo).
-- p_id_terapeuta NULL = el usuario no es terapeuta (administrador o recepcion) y puede ver a todos.
CREATE FUNCTION fn_puede_ver_paciente(
   p_id_terapeuta BIGINT,
   p_id_paciente BIGINT
)
RETURNS BOOLEAN
LANGUAGE sql
AS $$
    SELECT p_id_terapeuta IS NULL
        OR EXISTS (SELECT 1 FROM asignaciones
                    WHERE id_paciente = p_id_paciente
                      AND id_terapeuta = p_id_terapeuta
                      AND estado = 'activa');
$$;


-- Inicio de sesion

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


-- Pacientes

-- p_busqueda: nombre, apellido o codigo (NULL = sin filtro)
-- p_id_terapeuta: si lo pide un terapeuta, solo salen sus pacientes con caso activo (NULL = todos)
CREATE PROCEDURE sp_obtenerpacientes(
   IN p_busqueda VARCHAR(100),
   IN p_id_terapeuta BIGINT,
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
      WHERE (p_busqueda IS NULL
             OR p.nombres || ' ' || p.apellidos ILIKE '%' || p_busqueda || '%'
             OR p.codigo_paciente ILIKE '%' || p_busqueda || '%')
        AND (p_id_terapeuta IS NULL OR a.id_terapeuta = p_id_terapeuta)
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
             g.texto, fn_adherencia(p.id_paciente)
      FROM pacientes p
      LEFT JOIN asignaciones a ON a.id_paciente = p.id_paciente AND a.estado = 'activa'
      LEFT JOIN terapeutas t   ON t.id_terapeuta = a.id_terapeuta
      LEFT JOIN generos g      ON g.valor = p.genero
      INNER JOIN estados_paciente e ON e.valor = p.estado
      WHERE p.id_paciente = p_id_paciente;
END;
$$;

-- Registra al paciente y su caso con el terapeuta elegido, en la misma
-- transaccion: si algo falla no se guarda nada.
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
   IN p_id_terapeuta BIGINT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_id_paciente BIGINT;
    v_duplicado   VARCHAR(20);
    v_terapeuta   VARCHAR(20);
BEGIN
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

    INSERT INTO asignaciones (id_paciente, id_terapeuta)
    VALUES (v_id_paciente, p_id_terapeuta);
END;
$$;

-- Actualiza los datos personales del paciente (el terapeuta se elige al registrarlo)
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
  IN p_tel_emergencia VARCHAR(30)
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_estado VARCHAR(20);
BEGIN
    SELECT estado INTO v_estado FROM pacientes WHERE id_paciente = p_id_paciente;

    IF v_estado IS NULL OR v_estado <> 'activo' THEN
        RAISE EXCEPTION 'Solo se pueden editar pacientes activos';
    END IF;

    IF p_fecha_nacimiento > CURRENT_DATE THEN
        RAISE EXCEPTION 'La fecha de nacimiento no puede ser futura';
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


-- Terapeutas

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
-- No se da de baja a quien todavia tiene pacientes activos.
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
        RAISE EXCEPTION 'El terapeuta tiene % pacientes activos; no se puede dar de baja', v_casos;
    END IF;

    UPDATE terapeutas SET estado = 'inactivo' WHERE id_terapeuta = p_id_terapeuta;
    UPDATE usuarios SET activo = false WHERE id_terapeuta = p_id_terapeuta;
END;
$$;


-- Sesiones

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

-- Programa una sesion con el terapeuta del paciente: el paciente debe tener un caso activo
-- y la fecha debe ser futura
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
    v_estado VARCHAR(20);
    v_fecha  TIMESTAMP;
BEGIN
    SELECT estado, fecha_hora INTO v_estado, v_fecha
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
    v_estado VARCHAR(20);
    v_fecha  TIMESTAMP;
BEGIN
    SELECT estado, fecha_hora INTO v_estado, v_fecha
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

    UPDATE sesiones SET estado = p_estado WHERE id_sesion = p_id_sesion;
END;
$$;


-- Bitacora

-- Anota un inicio (LOGIN) o cierre (LOGOUT) de sesion; al entrar tambien guarda el ultimo acceso.
-- Los cambios a pacientes y sesiones los anotan los triggers de 07_triggers.sql.
CREATE PROCEDURE sp_registraacceso(
   IN p_id_usuario BIGINT,
   IN p_operacion VARCHAR(10)
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_operacion NOT IN ('LOGIN', 'LOGOUT') THEN
        RAISE EXCEPTION 'Operación de acceso no válida: %', p_operacion;
    END IF;

    INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
    VALUES (p_id_usuario, 'usuarios', p_operacion, p_id_usuario,
            CASE WHEN p_operacion = 'LOGIN' THEN 'Inicio de sesión' ELSE 'Cierre de sesión' END);

    IF p_operacion = 'LOGIN' THEN
        UPDATE usuarios SET ultimo_acceso = CURRENT_TIMESTAMP WHERE id_usuario = p_id_usuario;
    END IF;
END;
$$;

-- Ultimos 200 movimientos de la bitacora, del mas reciente al mas antiguo.
-- p_tabla: pacientes, sesiones o usuarios (NULL = todas)
CREATE PROCEDURE sp_obtenerbitacora(
   IN p_tabla VARCHAR(50),
   OUT p_bitacora REFCURSOR
)
LANGUAGE plpgsql
AS $$
BEGIN
    p_bitacora := 'cursor_bitacora';

    OPEN p_bitacora FOR
      SELECT to_char(b.fecha, 'DD/MM/YYYY HH24:MI'),
             COALESCE(u.usuario, '(directo en la base)'),
             r.nombre, b.tabla, b.operacion, b.detalle
      FROM bitacora b
      LEFT JOIN usuarios u ON u.id_usuario = b.id_usuario
      LEFT JOIN roles r    ON r.id_rol = u.id_rol
      WHERE p_tabla IS NULL OR b.tabla = p_tabla
      ORDER BY b.fecha DESC, b.id_bitacora DESC
      LIMIT 200;
END;
$$;
