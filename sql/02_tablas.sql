
CREATE TABLE areas (
  id_area      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre       VARCHAR(100) NOT NULL,
  descripcion  TEXT,
  CONSTRAINT uq_areas_nombre UNIQUE (nombre)
);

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

CREATE TABLE roles (
  id_rol       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre       VARCHAR(30)  NOT NULL,
  descripcion  VARCHAR(200),
  CONSTRAINT uq_roles_nombre UNIQUE (nombre)
);

CREATE TABLE usuarios (
  id_usuario       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre_usuario   VARCHAR(50)  NOT NULL,
  password_hash    VARCHAR(255) NOT NULL,
  nombre_completo  VARCHAR(150) NOT NULL,
  email            VARCHAR(150),
  id_rol           BIGINT       NOT NULL,
  id_terapeuta     BIGINT,
  activo           BOOLEAN      NOT NULL DEFAULT true,
  ultimo_acceso    TIMESTAMP,
  fecha_registro   TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT uq_usuarios_nombre    UNIQUE (nombre_usuario),
  CONSTRAINT uq_usuarios_email     UNIQUE (email),
  CONSTRAINT uq_usuarios_terapeuta UNIQUE (id_terapeuta),
  CONSTRAINT fk_usuarios_rol       FOREIGN KEY (id_rol) REFERENCES roles (id_rol),
  CONSTRAINT fk_usuarios_terapeuta FOREIGN KEY (id_terapeuta) REFERENCES terapeutas (id_terapeuta)
);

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

CREATE UNIQUE INDEX uq_asignacion_activa ON asignaciones (id_paciente) WHERE estado = 'activa';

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

CREATE UNIQUE INDEX uq_plan_vigente ON planes_terapeuticos (id_asignacion) WHERE estado = 'vigente';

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

CREATE TABLE avances_objetivo (
  id_avance        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_objetivo      BIGINT       NOT NULL,
  fecha            TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  valor_observado  NUMERIC(8,2) NOT NULL,
  CONSTRAINT fk_avances_objetivo FOREIGN KEY (id_objetivo) REFERENCES objetivos (id_objetivo)
);

CREATE TABLE modalidades (
  codigo  VARCHAR(20) PRIMARY KEY,
  nombre  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_sesion (
  codigo           VARCHAR(20) PRIMARY KEY,
  nombre           VARCHAR(50) NOT NULL,
  permite_cambios  BOOLEAN     NOT NULL DEFAULT true
);

CREATE TABLE sesiones (
  id_sesion      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_asignacion  BIGINT       NOT NULL,
  numero_sesion  INTEGER      NOT NULL,
  fecha_hora     TIMESTAMP    NOT NULL,
  duracion_min   SMALLINT     NOT NULL DEFAULT 50,
  modalidad      VARCHAR(20)  NOT NULL,
  motivo         VARCHAR(200),
  observaciones  TEXT,
  proxima_accion VARCHAR(300),
  estado         VARCHAR(20)  NOT NULL DEFAULT 'programada',
  CONSTRAINT uq_sesiones_numero      UNIQUE (id_asignacion, numero_sesion),
  CONSTRAINT chk_sesiones_duracion   CHECK (duracion_min BETWEEN 15 AND 180),
  CONSTRAINT fk_sesiones_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignaciones (id_asignacion),
  CONSTRAINT fk_sesiones_modalidad  FOREIGN KEY (modalidad) REFERENCES modalidades (codigo),
  CONSTRAINT fk_sesiones_estado     FOREIGN KEY (estado) REFERENCES estados_sesion (codigo)
);

CREATE TABLE tipos_actividad (
  id_tipo_actividad  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre             VARCHAR(100) NOT NULL,
  descripcion        VARCHAR(300),
  CONSTRAINT uq_tipos_actividad_nombre UNIQUE (nombre)
);

CREATE TABLE actividades_sesion (
  id_actividad       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion          BIGINT       NOT NULL,
  id_tipo_actividad  BIGINT       NOT NULL,
  descripcion        VARCHAR(300),
  duracion_min       SMALLINT,
  CONSTRAINT chk_actividades_duracion CHECK (duracion_min IS NULL OR duracion_min BETWEEN 1 AND 180),
  CONSTRAINT fk_actividades_sesion FOREIGN KEY (id_sesion) REFERENCES sesiones (id_sesion),
  CONSTRAINT fk_actividades_tipo   FOREIGN KEY (id_tipo_actividad) REFERENCES tipos_actividad (id_tipo_actividad)
);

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

CREATE TABLE historial_estados_sesion (
  id_historial     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion        BIGINT      NOT NULL,
  estado_anterior  VARCHAR(20) NOT NULL,
  estado_nuevo     VARCHAR(20) NOT NULL,
  id_usuario       BIGINT,
  fecha            TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_historial_sesion  FOREIGN KEY (id_sesion) REFERENCES sesiones (id_sesion),
  CONSTRAINT fk_historial_usuario FOREIGN KEY (id_usuario) REFERENCES usuarios (id_usuario)
);

CREATE TABLE bitacora (
  id_bitacora  BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_usuario   BIGINT,
  tabla        VARCHAR(50)  NOT NULL,
  operacion    VARCHAR(10)  NOT NULL,
  id_registro  BIGINT,
  detalle      VARCHAR(300),
  fecha        TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT chk_bitacora_operacion CHECK (operacion IN ('INSERT', 'UPDATE', 'DELETE', 'LOGIN', 'LOGOUT')),
  CONSTRAINT fk_bitacora_usuario FOREIGN KEY (id_usuario) REFERENCES usuarios (id_usuario)
);

-- Indices en las columnas de llave foranea (PostgreSQL no los crea solo)
CREATE INDEX ix_terapeutas_area          ON terapeutas (id_area);
CREATE INDEX ix_usuarios_rol             ON usuarios (id_rol);
CREATE INDEX ix_consentimientos_paciente ON consentimientos (id_paciente);
CREATE INDEX ix_asignaciones_paciente    ON asignaciones (id_paciente);
CREATE INDEX ix_asignaciones_terapeuta   ON asignaciones (id_terapeuta);
CREATE INDEX ix_planes_asignacion        ON planes_terapeuticos (id_asignacion);
CREATE INDEX ix_objetivos_plan           ON objetivos (id_plan);
CREATE INDEX ix_avances_objetivo         ON avances_objetivo (id_objetivo);
CREATE INDEX ix_sesiones_asignacion      ON sesiones (id_asignacion);
CREATE INDEX ix_sesiones_fecha           ON sesiones (fecha_hora);
CREATE INDEX ix_acuerdos_sesion          ON acuerdos (id_sesion);
CREATE INDEX ix_actividades_sesion       ON actividades_sesion (id_sesion);
CREATE INDEX ix_actividades_tipo         ON actividades_sesion (id_tipo_actividad);
CREATE INDEX ix_historial_sesion         ON historial_estados_sesion (id_sesion);
CREATE INDEX ix_bitacora_usuario         ON bitacora (id_usuario);
CREATE INDEX ix_bitacora_fecha           ON bitacora (fecha);
