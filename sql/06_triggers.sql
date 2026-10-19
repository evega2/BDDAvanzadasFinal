
-- =====================================================================
-- Bitacora: una sola funcion para varias tablas.
-- TG_ARGV[0] = columna con el id, TG_ARGV[1] = columna que describe el registro,
-- TG_ARGV[2] = texto opcional que va antes de esa columna.
-- El usuario lo pone Flask en cada conexion con set_config('app.id_usuario', ...).
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_bitacora()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_usuario  BIGINT;
    v_fila     JSONB;
    v_anterior JSONB;
    v_detalle  VARCHAR(300);
BEGIN
    v_usuario := NULLIF(current_setting('app.id_usuario', true), '')::BIGINT;

    IF TG_OP = 'DELETE' THEN
        v_fila := to_jsonb(OLD);
    ELSE
        v_fila := to_jsonb(NEW);
    END IF;

    v_detalle := COALESCE(TG_ARGV[2], '') || COALESCE(left(v_fila ->> TG_ARGV[1], 200), '');

    IF TG_OP = 'UPDATE' THEN
        v_anterior := to_jsonb(OLD);
        IF v_anterior ->> 'estado' IS DISTINCT FROM v_fila ->> 'estado' THEN
            v_detalle := v_detalle || ' | estado: ' || (v_anterior ->> 'estado') || ' -> ' || (v_fila ->> 'estado');
        ELSE
            v_detalle := v_detalle || ' | datos actualizados';
        END IF;
    END IF;

    INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
    VALUES (v_usuario, TG_TABLE_NAME, TG_OP, (v_fila ->> TG_ARGV[0])::BIGINT, v_detalle);

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_pacientes
AFTER INSERT OR UPDATE OR DELETE ON pacientes
FOR EACH ROW EXECUTE FUNCTION fn_bitacora('id_paciente', 'codigo_paciente');

CREATE TRIGGER trg_bitacora_terapeutas
AFTER INSERT OR UPDATE OR DELETE ON terapeutas
FOR EACH ROW EXECUTE FUNCTION fn_bitacora('id_terapeuta', 'apellidos');

CREATE TRIGGER trg_bitacora_asignaciones
AFTER INSERT OR UPDATE OR DELETE ON asignaciones
FOR EACH ROW EXECUTE FUNCTION fn_bitacora('id_asignacion', 'motivo');

CREATE TRIGGER trg_bitacora_planes
AFTER INSERT OR UPDATE OR DELETE ON planes_terapeuticos
FOR EACH ROW EXECUTE FUNCTION fn_bitacora('id_plan', 'enfoque', 'Plan ');

CREATE TRIGGER trg_bitacora_sesiones
AFTER INSERT OR UPDATE OR DELETE ON sesiones
FOR EACH ROW EXECUTE FUNCTION fn_bitacora('id_sesion', 'numero_sesion', 'Sesión ');


-- =====================================================================
-- Una sesion en un estado que no permite cambios (cerrada) ya no se
-- modifica ni se borra, aunque alguien lo intente directo en psql.
-- =====================================================================
CREATE OR REPLACE FUNCTION fn_bloquea_sesion_cerrada()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_permite BOOLEAN;
BEGIN
    SELECT permite_cambios INTO v_permite FROM estados_sesion WHERE codigo = OLD.estado;

    IF NOT v_permite THEN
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
    INSERT INTO historial_estados_sesion (id_sesion, estado_anterior, estado_nuevo, id_usuario)
    VALUES (NEW.id_sesion, OLD.estado, NEW.estado,
            NULLIF(current_setting('app.id_usuario', true), '')::BIGINT);
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_historial_estado
AFTER UPDATE OF estado ON sesiones
FOR EACH ROW
WHEN (OLD.estado IS DISTINCT FROM NEW.estado)
EXECUTE FUNCTION fn_historial_estado_sesion();
