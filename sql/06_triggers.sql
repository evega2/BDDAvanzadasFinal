
-- =====================================================================
-- Bitacora: un trigger por tabla guarda quien hizo cada alta, cambio o borrado.
-- El usuario lo pone Flask en cada conexion con set_config('app.id_usuario', ...)
-- y el trigger lo lee con current_setting. Si no hay usuario (por ejemplo, un
-- cambio hecho directo en psql) se guarda NULL.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_usuario_actual()
RETURNS BIGINT
LANGUAGE plpgsql
AS $$
DECLARE
    v_texto TEXT;
BEGIN
    v_texto := current_setting('app.id_usuario', true);

    IF v_texto IS NULL OR v_texto = '' THEN
        RETURN NULL;
    END IF;

    RETURN v_texto::BIGINT;
END;
$$;

CREATE OR REPLACE FUNCTION fn_bitacora_pacientes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'pacientes', 'INSERT', NEW.id_paciente, NEW.codigo_paciente);
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.estado <> NEW.estado THEN
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'pacientes', 'UPDATE', NEW.id_paciente,
                    NEW.codigo_paciente || ' | estado: ' || OLD.estado || ' -> ' || NEW.estado);
        ELSE
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'pacientes', 'UPDATE', NEW.id_paciente,
                    NEW.codigo_paciente || ' | datos actualizados');
        END IF;
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'pacientes', 'DELETE', OLD.id_paciente, OLD.codigo_paciente);
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_pacientes
AFTER INSERT OR UPDATE OR DELETE ON pacientes
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_pacientes();

CREATE OR REPLACE FUNCTION fn_bitacora_terapeutas()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'terapeutas', 'INSERT', NEW.id_terapeuta, NEW.apellidos);
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.estado <> NEW.estado THEN
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'terapeutas', 'UPDATE', NEW.id_terapeuta,
                    NEW.apellidos || ' | estado: ' || OLD.estado || ' -> ' || NEW.estado);
        ELSE
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'terapeutas', 'UPDATE', NEW.id_terapeuta,
                    NEW.apellidos || ' | datos actualizados');
        END IF;
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'terapeutas', 'DELETE', OLD.id_terapeuta, OLD.apellidos);
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_terapeutas
AFTER INSERT OR UPDATE OR DELETE ON terapeutas
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_terapeutas();

CREATE OR REPLACE FUNCTION fn_bitacora_asignaciones()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'asignaciones', 'INSERT', NEW.id_asignacion, NEW.motivo);
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'asignaciones', 'UPDATE', NEW.id_asignacion,
                'estado: ' || OLD.estado || ' -> ' || NEW.estado);
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'asignaciones', 'DELETE', OLD.id_asignacion, OLD.motivo);
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_asignaciones
AFTER INSERT OR UPDATE OR DELETE ON asignaciones
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_asignaciones();

CREATE OR REPLACE FUNCTION fn_bitacora_planes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'planes_terapeuticos', 'INSERT', NEW.id_plan, 'Plan ' || NEW.enfoque);
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'planes_terapeuticos', 'UPDATE', NEW.id_plan,
                'estado: ' || OLD.estado || ' -> ' || NEW.estado);
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'planes_terapeuticos', 'DELETE', OLD.id_plan, 'Plan ' || OLD.enfoque);
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_planes
AFTER INSERT OR UPDATE OR DELETE ON planes_terapeuticos
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_planes();

CREATE OR REPLACE FUNCTION fn_bitacora_sesiones()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'sesiones', 'INSERT', NEW.id_sesion, 'Sesión ' || NEW.numero_sesion);
    ELSIF TG_OP = 'UPDATE' THEN
        IF OLD.estado <> NEW.estado THEN
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'sesiones', 'UPDATE', NEW.id_sesion,
                    'Sesión ' || NEW.numero_sesion || ' | estado: ' || OLD.estado || ' -> ' || NEW.estado);
        ELSE
            INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
            VALUES (fn_usuario_actual(), 'sesiones', 'UPDATE', NEW.id_sesion,
                    'Sesión ' || NEW.numero_sesion || ' | datos actualizados');
        END IF;
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'sesiones', 'DELETE', OLD.id_sesion, 'Sesión ' || OLD.numero_sesion);
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_sesiones
AFTER INSERT OR UPDATE OR DELETE ON sesiones
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_sesiones();


-- =====================================================================
-- Una sesion cerrada ya no se modifica ni se borra, aunque alguien lo
-- intente directo en psql.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_bloquea_sesion_cerrada()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.estado = 'cerrada' THEN
        RAISE EXCEPTION 'La sesión % está cerrada y no se puede modificar', OLD.id_sesion;
    END IF;

    IF TG_OP = 'DELETE' THEN
        RETURN OLD;
    END IF;
    RETURN NEW;
END;
$$;

CREATE TRIGGER trg_sesion_cerrada
BEFORE UPDATE OR DELETE ON sesiones
FOR EACH ROW EXECUTE FUNCTION fn_bloquea_sesion_cerrada();


-- =====================================================================
-- Historial: cada cambio de estado de una sesion queda registrado
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_historial_estado_sesion()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF OLD.estado <> NEW.estado THEN
        INSERT INTO historial_estados_sesion (id_sesion, estado_anterior, estado_nuevo, id_usuario)
        VALUES (NEW.id_sesion, OLD.estado, NEW.estado, fn_usuario_actual());
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_historial_estado
AFTER UPDATE ON sesiones
FOR EACH ROW EXECUTE FUNCTION fn_historial_estado_sesion();
