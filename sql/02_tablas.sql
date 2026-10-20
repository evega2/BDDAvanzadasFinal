
-- Catalogos de estados y valores fijos. La columna valor es la que se guarda en
-- cada tabla (llave foranea) y texto es lo que se muestra en pantalla.
CREATE TABLE generos (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_paciente (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_terapeuta (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_asignacion (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_plan (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_objetivo (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_sesion (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE estados_acuerdo (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE modalidades (
  valor  VARCHAR(20) PRIMARY KEY,
  texto  VARCHAR(50) NOT NULL
);

CREATE TABLE roles (
  id_rol       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  nombre       VARCHAR(30) NOT NULL,
  descripcion  TEXT,
  CONSTRAINT uq_roles_nombre UNIQUE (nombre)
);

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
  CONSTRAINT fk_terapeutas_estado FOREIGN KEY (estado) REFERENCES estados_terapeuta (valor),
  CONSTRAINT fk_terapeutas_area FOREIGN KEY (id_area) REFERENCES areas (id_area)
);

-- Cuentas para entrar al sistema. Un usuario con rol de terapeuta se liga a su
-- registro en terapeutas; los demas roles (administrador, coordinador...) no.
CREATE TABLE usuarios (
  id_usuario       BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  usuario          VARCHAR(50)  NOT NULL,
  contrasena_hash  VARCHAR(255) NOT NULL,
  id_rol           BIGINT       NOT NULL,
  id_terapeuta     BIGINT,
  activo           BOOLEAN      NOT NULL DEFAULT true,
  fecha_registro   TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  ultimo_acceso    TIMESTAMP,
  CONSTRAINT uq_usuarios_usuario   UNIQUE (usuario),
  CONSTRAINT uq_usuarios_terapeuta UNIQUE (id_terapeuta),
  CONSTRAINT fk_usuarios_rol       FOREIGN KEY (id_rol)       REFERENCES roles (id_rol),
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
  CONSTRAINT fk_pacientes_genero FOREIGN KEY (genero) REFERENCES generos (valor),
  CONSTRAINT fk_pacientes_estado FOREIGN KEY (estado) REFERENCES estados_paciente (valor),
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
  CONSTRAINT fk_asignaciones_estado FOREIGN KEY (estado) REFERENCES estados_asignacion (valor),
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
  CONSTRAINT fk_planes_estado FOREIGN KEY (estado) REFERENCES estados_plan (valor),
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
  CONSTRAINT fk_objetivos_estado FOREIGN KEY (estado) REFERENCES estados_objetivo (valor),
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
  CONSTRAINT fk_sesiones_modalidad  FOREIGN KEY (modalidad) REFERENCES modalidades (valor),
  CONSTRAINT fk_sesiones_estado     FOREIGN KEY (estado) REFERENCES estados_sesion (valor),
  CONSTRAINT fk_sesiones_asignacion FOREIGN KEY (id_asignacion) REFERENCES asignaciones (id_asignacion)
);

CREATE TABLE acuerdos (
  id_acuerdo      BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion       BIGINT       NOT NULL,
  descripcion     VARCHAR(300) NOT NULL,
  fecha_limite    DATE,
  estado          VARCHAR(20)  NOT NULL DEFAULT 'pendiente',
  fecha_registro  TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_acuerdos_estado FOREIGN KEY (estado) REFERENCES estados_acuerdo (valor),
  CONSTRAINT fk_acuerdos_sesion FOREIGN KEY (id_sesion) REFERENCES sesiones (id_sesion)
);

-- Actividades realizadas en una sesion; id_objetivo es el objetivo del plan que
-- se trabajo con esa actividad (opcional)
CREATE TABLE actividades_sesion (
  id_actividad    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion       BIGINT       NOT NULL,
  id_objetivo     BIGINT,
  descripcion     VARCHAR(300) NOT NULL,
  fecha_registro  TIMESTAMP    DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_actividades_sesion   FOREIGN KEY (id_sesion)   REFERENCES sesiones (id_sesion),
  CONSTRAINT fk_actividades_objetivo FOREIGN KEY (id_objetivo) REFERENCES objetivos (id_objetivo)
);

-- Cada cambio de estado de una sesion (trae datos de prueba; la aplicacion todavia no la llena)
CREATE TABLE historial_estados_sesion (
  id_historial     BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  id_sesion        BIGINT      NOT NULL,
  estado_anterior  VARCHAR(20) NOT NULL,
  estado_nuevo     VARCHAR(20) NOT NULL,
  id_usuario       BIGINT,
  fecha            TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
  CONSTRAINT fk_historial_sesion   FOREIGN KEY (id_sesion)       REFERENCES sesiones (id_sesion),
  CONSTRAINT fk_historial_anterior FOREIGN KEY (estado_anterior) REFERENCES estados_sesion (valor),
  CONSTRAINT fk_historial_nuevo    FOREIGN KEY (estado_nuevo)    REFERENCES estados_sesion (valor),
  CONSTRAINT fk_historial_usuario  FOREIGN KEY (id_usuario)      REFERENCES usuarios (id_usuario)
);

-- Inicios y cierres de sesion de los usuarios (trae datos de prueba; la aplicacion todavia no la llena)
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

-- Indices sobre las llaves foraneas y las columnas que mas se filtran.
-- sesiones.id_asignacion ya queda cubierta por uq_sesiones_numero.
CREATE INDEX idx_terapeutas_area        ON terapeutas (id_area);
CREATE INDEX idx_usuarios_rol           ON usuarios (id_rol);
CREATE INDEX idx_consent_paciente       ON consentimientos (id_paciente);
CREATE INDEX idx_asignaciones_paciente  ON asignaciones (id_paciente);
CREATE INDEX idx_asignaciones_terapeuta ON asignaciones (id_terapeuta);
CREATE INDEX idx_planes_asignacion      ON planes_terapeuticos (id_asignacion);
CREATE INDEX idx_objetivos_plan         ON objetivos (id_plan);
CREATE INDEX idx_avances_objetivo       ON avances_objetivo (id_objetivo);
CREATE INDEX idx_sesiones_fecha         ON sesiones (fecha_hora);
CREATE INDEX idx_sesiones_estado        ON sesiones (estado);
CREATE INDEX idx_acuerdos_sesion        ON acuerdos (id_sesion);
CREATE INDEX idx_actividades_sesion     ON actividades_sesion (id_sesion);
CREATE INDEX idx_actividades_objetivo   ON actividades_sesion (id_objetivo);
CREATE INDEX idx_historial_sesion       ON historial_estados_sesion (id_sesion);
CREATE INDEX idx_bitacora_usuario       ON bitacora (id_usuario);
CREATE INDEX idx_bitacora_fecha         ON bitacora (fecha);

-- Catalogos para mostrar fechas en espanol
CREATE TABLE dias_semana (
  numero  INTEGER PRIMARY KEY,
  nombre  VARCHAR(20) NOT NULL
);

CREATE TABLE meses (
  numero  INTEGER PRIMARY KEY,
  nombre  VARCHAR(20) NOT NULL
);
