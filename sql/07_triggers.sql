-- Triggers: reglas que la base cumple sola, sin importar si el cambio viene de la
-- aplicacion o de alguien escribiendo directo en psql.
-- Se cargan al final (despues de 06_fechas_demo.sql), para que no se disparen con los datos de prueba.


-- Quien esta haciendo el cambio. Flask lo guarda en cada conexion con
--   SELECT set_config('app.id_usuario', '<id>', false)
-- y aqui se lee. Si no hay usuario (un cambio hecho en psql) regresa NULL.
CREATE FUNCTION fn_usuario_actual()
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


-- 1. Una sesion cerrada ya no se modifica ni se borra (BEFORE: se revisa antes del cambio
--    y el RAISE EXCEPTION lo cancela).
CREATE FUNCTION fn_bloquea_sesion_cerrada()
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


-- 2. Cada cambio de estado de una sesion queda en historial_estados_sesion (AFTER: ya paso el cambio)
CREATE FUNCTION fn_historial_estado_sesion()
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


-- 3. Al registrar un avance, el objetivo se actualiza solo: su valor actual pasa a ser el
--    valor observado y su estado cambia segun el porcentaje (fn_porcentaje_avance).
CREATE FUNCTION fn_actualiza_objetivo()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_inicial NUMERIC;
    v_meta    NUMERIC;
BEGIN
    SELECT valor_inicial, valor_meta INTO v_inicial, v_meta
      FROM objetivos WHERE id_objetivo = NEW.id_objetivo;

    UPDATE objetivos SET
         valor_actual = NEW.valor_observado,
         fecha_actualizacion = NEW.fecha,
         estado = CASE
                    WHEN fn_porcentaje_avance(v_inicial, NEW.valor_observado, v_meta) >= 100 THEN 'logrado'
                    ELSE 'en_progreso'
                  END
     WHERE id_objetivo = NEW.id_objetivo;

    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_avance_objetivo
AFTER INSERT ON avances_objetivo
FOR EACH ROW EXECUTE FUNCTION fn_actualiza_objetivo();


-- 4. Bitacora de pacientes: quien registro o modifico a cada paciente.
--    TG_OP dice que operacion fue (INSERT o UPDATE).
CREATE FUNCTION fn_bitacora_pacientes()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
    VALUES (fn_usuario_actual(), 'pacientes', TG_OP, NEW.id_paciente,
            NEW.codigo_paciente || ' (' || NEW.estado || ')');
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_pacientes
AFTER INSERT OR UPDATE ON pacientes
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_pacientes();


-- 5. Bitacora de sesiones: quien programo, reprogramo o cambio de estado cada sesion.
CREATE FUNCTION fn_bitacora_sesiones()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'UPDATE' AND OLD.estado <> NEW.estado THEN
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'sesiones', TG_OP, NEW.id_sesion,
                'Sesión ' || NEW.numero_sesion || ': ' || OLD.estado || ' -> ' || NEW.estado);
    ELSE
        INSERT INTO bitacora (id_usuario, tabla, operacion, id_registro, detalle)
        VALUES (fn_usuario_actual(), 'sesiones', TG_OP, NEW.id_sesion,
                'Sesión ' || NEW.numero_sesion || ' (' || NEW.estado || ')');
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_bitacora_sesiones
AFTER INSERT OR UPDATE ON sesiones
FOR EACH ROW EXECUTE FUNCTION fn_bitacora_sesiones();
