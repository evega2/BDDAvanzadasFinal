-- Los datos de 03_datos.sql se generaron el 18/10/2026: lo que paso antes de ese dia esta en el
-- pasado y las sesiones despues de ese dia son las proximas. Este script recorre todas las fechas
-- los dias que han pasado desde entonces, asi "hoy" en los datos vuelve a ser hoy y la agenda,
-- los indicadores y las graficas tienen informacion reciente.
--
-- Se corre UNA sola vez, justo despues de 03_datos.sql y antes de 07_triggers.sql
-- (el trigger de sesiones cerradas no dejaria mover las sesiones cerradas).
-- Todo va en una transaccion: o se mueven todas las fechas o ninguna.

BEGIN;

UPDATE terapeutas SET fecha_registro = fecha_registro + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE usuarios SET
       fecha_registro = fecha_registro + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day',
       ultimo_acceso  = ultimo_acceso  + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE pacientes SET fecha_registro = fecha_registro + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE consentimientos SET fecha_aceptacion = fecha_aceptacion + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

-- En las columnas DATE basta con sumar el numero de dias
UPDATE asignaciones SET
       fecha_inicio = fecha_inicio + (CURRENT_DATE - DATE '2026-10-18'),
       fecha_fin    = fecha_fin    + (CURRENT_DATE - DATE '2026-10-18');

UPDATE planes_terapeuticos SET
       fecha_inicio   = fecha_inicio   + (CURRENT_DATE - DATE '2026-10-18'),
       fecha_revision = fecha_revision + (CURRENT_DATE - DATE '2026-10-18');

UPDATE objetivos SET
       fecha_objetivo      = fecha_objetivo + (CURRENT_DATE - DATE '2026-10-18'),
       fecha_actualizacion = fecha_actualizacion + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE avances_objetivo SET fecha = fecha + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE sesiones SET fecha_hora = fecha_hora + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE acuerdos SET
       fecha_limite   = fecha_limite + (CURRENT_DATE - DATE '2026-10-18'),
       fecha_registro = fecha_registro + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE actividades_sesion SET fecha_registro = fecha_registro + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE historial_estados_sesion SET fecha = fecha + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

UPDATE bitacora SET fecha = fecha + (CURRENT_DATE - DATE '2026-10-18') * INTERVAL '1 day';

COMMIT;
