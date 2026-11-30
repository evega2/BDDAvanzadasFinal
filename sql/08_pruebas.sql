-- Pruebas funcionales de la base de datos (reglas de negocio, restricciones, triggers,
-- funciones y transacciones). Se corre con:
--   psql -e -h localhost -U terapia_user -d terapia -f sql/08_pruebas.sql
-- Las pruebas que DEBEN FALLAR muestran el ERROR que lanza la base. Las que modifican datos
-- van entre BEGIN y ROLLBACK, asi la base queda igual que antes de correr el script.
-- Usa los datos de 03_datos.sql: paciente 1 (Mariana Salinas, terapeuta 6), terapeuta 12
-- inactivo, sesion 1 cerrada, sesion 13 programada (paciente 1) y objetivo 3 (paciente 1).

\echo
\echo '== P01. Programar una sesion en el pasado (DEBE FALLAR: sp_insertasesion) =='
CALL sp_insertasesion(1, (now() - INTERVAL '1 day')::TIMESTAMP, 50::SMALLINT, 'presencial', 'Prueba');

\echo
\echo '== P02. Registrar un paciente duplicado (DEBE FALLAR: mismo nombre y fecha de nacimiento) =='
CALL sp_insertapaciente('Mariana', 'Salinas Hernández', '1974-02-22', 'F', NULL, NULL, NULL, NULL, NULL, 6);

\echo
\echo '== P03. Asignar un paciente a un terapeuta inactivo (DEBE FALLAR) =='
CALL sp_insertapaciente('Nuevo', 'Prueba Inactivo', '1990-01-01', NULL, NULL, NULL, NULL, NULL, NULL, 12);

\echo
\echo '== P04. Sesion de 200 minutos (DEBE FALLAR: CHECK chk_sesiones_duracion, 15 a 180) =='
CALL sp_insertasesion(1, (now() + INTERVAL '2 days')::TIMESTAMP, 200::SMALLINT, 'presencial', 'Prueba');

\echo
\echo '== P05. Modalidad que no existe en el catalogo (DEBE FALLAR: llave foranea) =='
CALL sp_insertasesion(1, (now() + INTERVAL '2 days')::TIMESTAMP, 50::SMALLINT, 'zoom', 'Prueba');

\echo
\echo '== P06. Segundo caso activo para el mismo paciente (DEBE FALLAR: indice unico parcial) =='
INSERT INTO asignaciones (id_paciente, id_terapeuta) VALUES (1, 2);

\echo
\echo '== P07. Modificar una sesion cerrada directo en SQL (DEBE FALLAR: trigger trg_sesion_cerrada) =='
UPDATE sesiones SET motivo = 'Cambio no permitido' WHERE id_sesion = 1;

\echo
\echo '== P08. Borrar una sesion cerrada (DEBE FALLAR: trigger trg_sesion_cerrada) =='
DELETE FROM sesiones WHERE id_sesion = 1;

\echo
\echo '== P09. Registrar una actividad en una sesion que no esta en curso (DEBE FALLAR) =='
CALL sp_insertaactividad(13, NULL, 'Prueba');

\echo
\echo '== P10. Acuerdo con fecha limite pasada en una sesion en curso (DEBE FALLAR; se deshace con ROLLBACK) =='
BEGIN;
UPDATE sesiones SET estado = 'en_curso' WHERE id_sesion = 13;
CALL sp_insertaacuerdo(13, 'Prueba', CURRENT_DATE - 1);
ROLLBACK;

\echo
\echo '== P11. Avance de un objetivo que no es del paciente (DEBE FALLAR: el objetivo 3 es del paciente 1) =='
CALL sp_registraavance(2, 3, 2.0);

\echo
\echo '== P12. Funciones (DEBE FUNCIONAR): avance que sube y que baja = 50, adherencia, acceso del terapeuta =='
SELECT fn_porcentaje_avance(10, 15, 20) AS meta_subir,
       fn_porcentaje_avance(20, 14, 8)  AS meta_bajar,
       fn_adherencia(1)                 AS adherencia_paciente_1,
       fn_puede_ver_paciente(6, 1)      AS terapeuta_6_ve_paciente_1,
       fn_puede_ver_paciente(2, 1)      AS terapeuta_2_ve_paciente_1;
SELECT * FROM fn_sesiones_estado(CURRENT_DATE - 30, CURRENT_DATE);

\echo
\echo '== P13. Transaccion con ROLLBACK (DEBE FUNCIONAR): se registra un paciente, el trigger lo anota en la bitacora y todo se deshace =='
BEGIN;
SELECT set_config('app.id_usuario', '2', true);
CALL sp_insertapaciente('Prueba', 'Rollback', '1995-05-05', NULL, NULL, NULL, NULL, NULL, NULL, 6);
SELECT codigo_paciente, estado FROM pacientes WHERE apellidos = 'Rollback';
SELECT id_usuario, tabla, operacion, detalle FROM bitacora ORDER BY id_bitacora DESC LIMIT 1;
ROLLBACK;
SELECT COUNT(*) AS pacientes_despues_del_rollback FROM pacientes WHERE apellidos = 'Rollback';

\echo
\echo '== P14. Trigger trg_avance_objetivo (DEBE FUNCIONAR): al llegar a la meta el objetivo queda logrado =='
BEGIN;
SELECT valor_actual, estado FROM objetivos WHERE id_objetivo = 3;
CALL sp_registraavance(1, 3, 1.0);
SELECT valor_actual, estado, fn_porcentaje_avance(valor_inicial, valor_actual, valor_meta) AS avance
  FROM objetivos WHERE id_objetivo = 3;
ROLLBACK;

\echo
\echo '== P15. Triggers de historial y bitacora de sesiones (DEBE FUNCIONAR) =='
BEGIN;
SELECT set_config('app.id_usuario', '3', true);
CALL sp_cambiaestadosesion(13, 'confirmada');
SELECT estado_anterior, estado_nuevo, id_usuario FROM historial_estados_sesion
 WHERE id_sesion = 13 ORDER BY id_historial DESC LIMIT 1;
SELECT id_usuario, tabla, operacion, detalle FROM bitacora ORDER BY id_bitacora DESC LIMIT 1;
ROLLBACK;

\echo
\echo '== P16. Objetos de la base (minimos: 20 tablas, 20 procedimientos, 5 vistas, 5 triggers) =='
SELECT (SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = 'public' AND table_type = 'BASE TABLE') AS tablas,
       (SELECT COUNT(*) FROM information_schema.views WHERE table_schema = 'public') AS vistas,
       (SELECT COUNT(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public' AND p.prokind = 'p') AS procedimientos,
       (SELECT COUNT(*) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
         WHERE n.nspname = 'public' AND p.prokind = 'f' AND p.prorettype <> 'trigger'::regtype) AS funciones,
       (SELECT COUNT(*) FROM pg_trigger WHERE NOT tgisinternal) AS triggers;
