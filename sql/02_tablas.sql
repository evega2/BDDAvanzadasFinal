-- =====================================================================
-- 02_tablas.sql
-- Tablas del proyecto (versión Parcial 2: solo PostgreSQL), 10 tablas.
--     psql -U terapia_user -d terapia -f 02_tablas.sql
--
-- Orden de creación: primero las tablas que no dependen de nadie
-- (catálogos), después las que tienen llaves foráneas hacia ellas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Catálogo de áreas de atención (equivale a "especialidades" de clinica)
-- ---------------------------------------------------------------------
CREATE TABLE areas (
  id_area      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre       VARCHAR(100) NOT NULL,
  descripcion  TEXT,
  CONSTRAINT uq_areas_nombre UNIQUE (nombre)
);

-- ---------------------------------------------------------------------
-- Terapeutas
-- ---------------------------------------------------------------------
CREATE TABLE terapeutas (
  id_terapeuta        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombres             VARCHAR(100) NOT NULL,
  apellidos           VARCHAR(100) NOT NULL,
  cedula_profesional  VARCHAR(50)  NOT NULL,
  email               VARCHAR(150),
  telefono            VARCHAR(30),
  id_area             BIGINT       NOT NULL,
  estado              VARCHAR(20)  NOT NULL DEFAULT 'activo',
  fecha_registro      TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT uq_terapeutas_cedula UNIQUE (cedula_profesional),
  CONSTRAINT uq_terapeutas_email  UNIQUE (email),
  CONSTRAINT chk_terapeutas_estado CHECK (estado IN ('activo', 'inactivo')),
  CONSTRAINT fk_terapeutas_area FOREIGN KEY (id_area) REFERENCES areas (id_area)
);

-- ---------------------------------------------------------------------
-- Pacientes
-- codigo_paciente es el identificador que no revela datos personales
-- (PAC-2026-000001). Lo genera el DEFAULT con una secuencia, así nunca
-- se repite aunque dos registros lleguen al mismo tiempo.
-- ---------------------------------------------------------------------
CREATE SEQUENCE seq_codigo_paciente;

CREATE TABLE pacientes (
  id_paciente          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  codigo_paciente      VARCHAR(20)  NOT NULL
                       DEFAULT ('PAC-' || to_char(CURRENT_DATE, 'YYYY') || '-' ||
                                lpad(nextval('seq_codigo_paciente')::TEXT, 6, '0')),
  nombres              VARCHAR(100) NOT NULL,
  apellidos            VARCHAR(100) NOT NULL,
  fecha_nacimiento     DATE         NOT NULL,
  genero               VARCHAR(20),
  email                VARCHAR(150),
  telefono             VARCHAR(30),
  direccion            TEXT,
  contacto_emergencia  VARCHAR(150),
  telefono_emergencia  VARCHAR(30),
  estado               VARCHAR(20)  NOT NULL DEFAULT 'activo',
  fecha_registro       TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT uq_pacientes_codigo UNIQUE (codigo_paciente),
  CONSTRAINT chk_pacientes_genero CHECK (genero IN ('M', 'F', 'O', 'NO_ESPECIFICADO')),
  CONSTRAINT chk_pacientes_estado CHECK (estado IN ('activo', 'inactivo', 'alta')),
  CONSTRAINT chk_pacientes_fecha  CHECK (fecha_nacimiento <= CURRENT_DATE)
);

-- ---------------------------------------------------------------------
-- Consentimientos (uno o más por paciente: versiones del aviso)
-- ON DELETE CASCADE: el consentimiento no tiene sentido sin su paciente
-- ---------------------------------------------------------------------
CREATE TABLE consentimientos (
  id_consentimiento       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_paciente             BIGINT      NOT NULL,
  version_aviso           VARCHAR(10) NOT NULL DEFAULT 'v1',
  acepta_tratamiento      BOOLEAN     NOT NULL,
  acepta_uso_anonimizado  BOOLEAN     NOT NULL DEFAULT false,
  fecha_aceptacion        TIMESTAMP   DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT chk_consent_tratamiento CHECK (acepta_tratamiento = true),
  CONSTRAINT fk_consent_paciente FOREIGN KEY (id_paciente)
             REFERENCES pacientes (id_paciente) ON DELETE CASCADE
);

-- ---------------------------------------------------------------------
-- Asignaciones terapeuta-paciente (llave del control de acceso)
-- ---------------------------------------------------------------------
CREATE TABLE asignaciones (
  id_asignacion  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_paciente    BIGINT       NOT NULL,
  id_terapeuta   BIGINT       NOT NULL,
  fecha_inicio   DATE         NOT NULL DEFAULT CURRENT_DATE,
  fecha_fin      DATE,
  motivo         VARCHAR(200),
  estado         VARCHAR(20)  NOT NULL DEFAULT 'activa',
  CONSTRAINT chk_asignaciones_estado CHECK (estado IN ('activa', 'suspendida', 'finalizada')),
  CONSTRAINT chk_asignaciones_fechas CHECK (fecha_fin IS NULL OR fecha_fin >= fecha_inicio),
  CONSTRAINT fk_asignaciones_paciente  FOREIGN KEY (id_paciente)  REFERENCES pacientes (id_paciente),
  CONSTRAINT fk_asignaciones_terapeuta FOREIGN KEY (id_terapeuta) REFERENCES terapeutas (id_terapeuta)
);

-- Un paciente solo puede tener UNA asignación activa (índice único parcial)
CREATE UNIQUE INDEX uq_asignacion_activa ON asignaciones (id_paciente) WHERE estado = 'activa';

-- ---------------------------------------------------------------------
-- Planes terapéuticos
-- ---------------------------------------------------------------------
CREATE TABLE planes_terapeuticos (
  id_plan           BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_asignacion     BIGINT      NOT NULL,
  objetivo_general  TEXT        NOT NULL,
  enfoque           VARCHAR(50),
  fecha_inicio      DATE        NOT NULL DEFAULT CURRENT_DATE,
  fecha_revision    DATE        NOT NULL,
  estado            VARCHAR(20) NOT NULL DEFAULT 'vigente',
  CONSTRAINT chk_planes_estado CHECK (estado IN ('vigente', 'en_revision', 'cerrado')),
  CONSTRAINT chk_planes_fechas CHECK (fecha_revision >= fecha_inicio),
  CONSTRAINT fk_planes_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignaciones (id_asignacion)
);

-- Un solo plan vigente por asignación
CREATE UNIQUE INDEX uq_plan_vigente ON planes_terapeuticos (id_asignacion) WHERE estado = 'vigente';

-- ---------------------------------------------------------------------
-- Objetivos del plan (medibles)
-- ---------------------------------------------------------------------
CREATE TABLE objetivos (
  id_objetivo          BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_plan              BIGINT        NOT NULL,
  descripcion          VARCHAR(300)  NOT NULL,
  indicador            VARCHAR(150)  NOT NULL,
  valor_inicial        NUMERIC(8,2)  NOT NULL,
  valor_meta           NUMERIC(8,2)  NOT NULL,
  valor_actual         NUMERIC(8,2),
  fecha_objetivo       DATE,
  estado               VARCHAR(20)   NOT NULL DEFAULT 'pendiente',
  fecha_actualizacion  TIMESTAMP,
  CONSTRAINT chk_objetivos_estado CHECK (estado IN ('pendiente', 'en_progreso', 'logrado', 'descartado')),
  CONSTRAINT chk_objetivos_meta   CHECK (valor_meta <> valor_inicial),
  CONSTRAINT fk_objetivos_plan FOREIGN KEY (id_plan) REFERENCES planes_terapeuticos (id_plan)
);

-- ---------------------------------------------------------------------
-- Historial de avances de cada objetivo (seguimiento longitudinal)
-- ---------------------------------------------------------------------
CREATE TABLE avances_objetivo (
  id_avance        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_objetivo      BIGINT       NOT NULL,
  fecha            TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  valor_observado  NUMERIC(8,2) NOT NULL,
  CONSTRAINT fk_avances_objetivo FOREIGN KEY (id_objetivo) REFERENCES objetivos (id_objetivo)
);

-- ---------------------------------------------------------------------
-- Sesiones (cita + sesión: el estado indica en qué punto va)
-- ---------------------------------------------------------------------
CREATE TABLE sesiones (
  id_sesion      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_asignacion  BIGINT       NOT NULL,
  numero_sesion  INTEGER      NOT NULL,
  fecha_hora     TIMESTAMP    NOT NULL,
  duracion_min   SMALLINT     NOT NULL DEFAULT 50,
  modalidad      VARCHAR(20)  NOT NULL,
  motivo         VARCHAR(200),
  estado         VARCHAR(20)  NOT NULL DEFAULT 'programada',
  CONSTRAINT uq_sesiones_numero      UNIQUE (id_asignacion, numero_sesion),
  CONSTRAINT chk_sesiones_duracion   CHECK (duracion_min BETWEEN 15 AND 180),
  CONSTRAINT chk_sesiones_modalidad  CHECK (modalidad IN ('presencial', 'videollamada', 'telefonica')),
  CONSTRAINT chk_sesiones_estado     CHECK (estado IN ('programada', 'confirmada', 'en_curso',
                                                       'cerrada', 'cancelada', 'no_asistio')),
  CONSTRAINT fk_sesiones_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignaciones (id_asignacion)
);

-- ---------------------------------------------------------------------
-- Acuerdos o tareas que se establecen en una sesión
-- (relacional para poder detectar los pendientes y vencidos)
-- ---------------------------------------------------------------------
CREATE TABLE acuerdos (
  id_acuerdo      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion       BIGINT       NOT NULL,
  descripcion     VARCHAR(300) NOT NULL,
  fecha_limite    DATE,
  estado          VARCHAR(20)  NOT NULL DEFAULT 'pendiente',
  fecha_registro  TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT chk_acuerdos_estado CHECK (estado IN ('pendiente', 'cumplido', 'cancelado')),
  CONSTRAINT fk_acuerdos_sesion FOREIGN KEY (id_sesion) REFERENCES sesiones (id_sesion)
);
