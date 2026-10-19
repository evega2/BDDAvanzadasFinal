-- Solo para bases cargadas con la version anterior de 04_procedimientos.sql.
-- Borra los procedimientos anteriores y crea los catalogos nuevos; despues hay que
-- volver a cargar 04_procedimientos.sql. Los datos de las tablas no se modifican.

BEGIN;

DROP PROCEDURE sp_obtenerpacientes;
DROP PROCEDURE sp_obtenerpaciente;
DROP PROCEDURE sp_insertapaciente;
DROP PROCEDURE sp_actualizapaciente;
DROP PROCEDURE sp_borrapaciente;
DROP PROCEDURE sp_resumenpaciente;
DROP PROCEDURE sp_sesionespaciente;
DROP PROCEDURE sp_objetivospaciente;
DROP PROCEDURE sp_obtenerterapeutas;
DROP PROCEDURE sp_obtenerareas;
DROP PROCEDURE sp_insertaterapeuta;
DROP PROCEDURE sp_obtenerasignaciones;
DROP PROCEDURE sp_pacientessinasignacion;
DROP PROCEDURE sp_terapeutasactivos;
DROP PROCEDURE sp_insertaasignacion;
DROP PROCEDURE sp_finalizaasignacion;
DROP PROCEDURE sp_asignacionesactivas;
DROP PROCEDURE sp_obtenerplanes;
DROP PROCEDURE sp_asignacionessinplan;
DROP PROCEDURE sp_insertaplan;
DROP PROCEDURE sp_planesvigentes;
DROP PROCEDURE sp_insertaobjetivo;
DROP PROCEDURE sp_actualizaobjetivo;
DROP PROCEDURE sp_obtenersesiones;
DROP PROCEDURE sp_proximassesiones;
DROP PROCEDURE sp_resumeninicio;
DROP PROCEDURE sp_insertasesion;
DROP PROCEDURE sp_actualizaestadosesion;
DROP PROCEDURE sp_acuerdospaciente;
DROP PROCEDURE sp_insertaacuerdo;
DROP PROCEDURE sp_actualizaacuerdo;
DROP PROCEDURE sp_obtenerpendientes;
DROP FUNCTION fn_edad;

-- Catalogos con el texto que se muestra en pantalla
CREATE TABLE etiquetas (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE dias_semana (
  numero  INTEGER PRIMARY KEY,
  nombre  VARCHAR(20) NOT NULL
);

CREATE TABLE meses (
  numero  INTEGER PRIMARY KEY,
  nombre  VARCHAR(20) NOT NULL
);

INSERT INTO etiquetas (valor, texto) VALUES
('activo', 'Activo'),
('inactivo', 'Inactivo'),
('alta', 'Alta'),
('activa', 'Activo'),
('suspendida', 'Suspendido'),
('finalizada', 'Cerrado'),
('vigente', 'Vigente'),
('en_revision', 'En revisión'),
('cerrado', 'Cerrado'),
('pendiente', 'Pendiente'),
('en_progreso', 'En progreso'),
('logrado', 'Logrado'),
('descartado', 'Descartado'),
('cumplido', 'Cumplido'),
('cancelado', 'Cancelado'),
('programada', 'Programada'),
('confirmada', 'Confirmada'),
('en_curso', 'En curso'),
('cerrada', 'Cerrada'),
('cancelada', 'Cancelada'),
('no_asistio', 'No asistió'),
('presencial', 'Presencial'),
('videollamada', 'Videollamada'),
('telefonica', 'Telefónica'),
('M', 'Masculino'),
('F', 'Femenino'),
('O', 'Otro'),
('NO_ESPECIFICADO', 'No especificado');

INSERT INTO dias_semana (numero, nombre) VALUES
(1, 'Lunes'),
(2, 'Martes'),
(3, 'Miércoles'),
(4, 'Jueves'),
(5, 'Viernes'),
(6, 'Sábado'),
(7, 'Domingo');

INSERT INTO meses (numero, nombre) VALUES
(1, 'enero'),
(2, 'febrero'),
(3, 'marzo'),
(4, 'abril'),
(5, 'mayo'),
(6, 'junio'),
(7, 'julio'),
(8, 'agosto'),
(9, 'septiembre'),
(10, 'octubre'),
(11, 'noviembre'),
(12, 'diciembre');

COMMIT;
