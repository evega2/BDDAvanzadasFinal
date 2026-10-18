# Requerimientos del Proyecto — EQUIPO 08

> Este documento compila de forma literal las instrucciones del proyecto. El texto no ha sido modificado; únicamente se organizó en secciones y listas de verificación (`- [ ]`) para facilitar el seguimiento.

## Índice

1. [Proyecto asignado](#1-proyecto-asignado)
2. [Lineamientos generales obligatorios](#2-lineamientos-generales-obligatorios)
3. [Arquitectura tecnológica obligatoria](#3-arquitectura-tecnológica-obligatoria)
4. [Requisitos obligatorios de bases de datos](#4-requisitos-obligatorios-de-bases-de-datos)
5. [Sugerencia para el desarrollo durante el semestre](#5-sugerencia-para-el-desarrollo-durante-el-semestre)
6. [Análisis base del proyecto](#6-análisis-base-del-proyecto)
7. [Razonamiento ingenieril para la solución de proyectos](#7-razonamiento-ingenieril-para-la-solución-de-proyectos)
8. [Documento de evidencia de razonamiento ingenieril (entregable)](#8-documento-de-evidencia-de-razonamiento-ingenieril-entregable)

---

## 1. Proyecto asignado

**Plataforma web para seguimiento terapéutico y evaluación longitudinal de salud mental (EQUIPO 08)**

### Objetivos

El proyecto deberá crear una plataforma para administrar el seguimiento terapéutico de pacientes mediante información estructurada y documentos clínicos flexibles.

El equipo deberá:

- [ ] Administrar pacientes, terapeutas y sesiones.
- [ ] Registrar planes terapéuticos.
- [ ] Aplicar cuestionarios psicométricos simulados.
- [ ] Registrar bitácoras emocionales.
- [ ] Administrar objetivos de tratamiento.
- [ ] Almacenar resúmenes de sesión.
- [ ] Generar resúmenes automáticos simulados.
- [ ] Registrar avances longitudinales.
- [ ] Identificar cambios relevantes en las puntuaciones.
- [ ] Proteger los datos mediante roles, cifrado y auditoría.
- [ ] Generar indicadores agregados sin exponer información sensible.

> **La plataforma deberá incluir avisos claros de que no sustituye la atención profesional ni debe utilizarse para responder automáticamente a emergencias.**

### Problema a resolver

El seguimiento terapéutico genera información diversa:

- Datos administrativos.
- Sesiones.
- Objetivos.
- Cuestionarios.
- Escalas.
- Respuestas abiertas.
- Bitácoras emocionales.
- Notas del terapeuta.
- Resúmenes.
- Cambios en el plan de intervención.

Los instrumentos pueden variar entre terapeutas y organizaciones. Por ello, un modelo completamente relacional puede resultar poco flexible.
También existe un reto de confidencialidad: no todos los usuarios deben poder consultar toda la información.

El sistema deberá separar los datos administrativos de los contenidos clínicos flexibles y mantener un control estricto de accesos.

### Aplicación web

Módulos:

- [ ] Usuarios.
- [ ] Terapeutas.
- [ ] Pacientes.
- [ ] Asignaciones terapeuta-paciente.
- [ ] Sesiones.
- [ ] Planes terapéuticos.
- [ ] Objetivos.
- [ ] Cuestionarios.
- [ ] Aplicaciones de instrumentos.
- [ ] Bitácoras emocionales.
- [ ] Resúmenes de sesión.
- [ ] Seguimiento longitudinal.
- [ ] Alertas administrativas.
- [ ] Tableros clínicos.
- [ ] Reportes anonimizados.
- [ ] Auditoría.

### Cómo podría resolverse

| PostgreSQL almacenará: | MongoDB almacenará: |
|---|---|
| Usuarios. | Cuestionarios variables. |
| Pacientes. | Respuestas. |
| Terapeutas. | Bitácoras emocionales. |
| Sesiones. | Resúmenes. |
| Planes. | Notas extensas. |
| Objetivos. | Historiales de edición. |
| Permisos. | Metadatos de los instrumentos. |
| Agenda. | |
| Estados. | |

Cada terapeuta únicamente podrá consultar los pacientes asignados. Los administradores podrán consultar indicadores generales, pero no necesariamente el contenido clínico completo.

Highcharts mostrará tendencias longitudinales y avance de objetivos.

---

## 2. Lineamientos generales obligatorios

Todos los proyectos deberán desarrollar una aplicación web funcional, pública y accesible mediante Internet. No se aceptarán aplicaciones que funcionen únicamente en una computadora local.

---

## 3. Arquitectura tecnológica obligatoria

Cada proyecto deberá utilizar:

- [ ] Python y Flask para el backend y la lógica de negocio.
- [ ] Jinja2 para la generación dinámica de las páginas web.
- [ ] HTML5 para la estructura de la interfaz.
- [ ] CSS3 para estilos, diseño responsivo y presentación.
- [ ] JavaScript para validaciones, interacción con el usuario y consumo de servicios.
- [ ] Highcharts para gráficas, tableros e indicadores.
- [ ] PostgreSQL como sistema manejador de base de datos relacional.
- [ ] MongoDB como sistema manejador de base de datos no relacional.
- [ ] Google Cloud Platform para publicar la aplicación y alojar los componentes principales de la solución.
  - [ ] Cloud SQL for PostgreSQL para la base de datos relacional.
  - [ ] MongoDB Atlas desplegado sobre Google Cloud Platform, o una instancia autorizada de MongoDB accesible desde la aplicación.
- [ ] Máquina virtual de Compute Engine para publicar la aplicación Flask.
- [ ] Cuenta en ubiquitous.udem.edu y Github para control de versiones, documentación y administración del código fuente y publicación de aplicación en la UDEM.

---

## 4. Requisitos obligatorios de bases de datos

Cada proyecto deberá incluir, como mínimo:

- [ ] Un modelo relacional normalizado hasta tercera forma normal.
- [ ] Un modelo documental diseñado específicamente para MongoDB.
- [ ] Al menos 20 tablas relacionadas en PostgreSQL.
- [ ] Al menos cuatro colecciones en MongoDB.
- [ ] Llaves primarias, llaves foráneas, restricciones, índices y reglas de integridad.
- [ ] Operaciones CRUD completas.
- [ ] Consultas que utilicen:
  - [ ] INNER JOIN.
  - [ ] LEFT JOIN.
  - [ ] RIGHT JOIN.
  - [ ] FULL OUTER JOIN.
  - [ ] CROSS JOIN.
  - [ ] SELF JOIN.
  - [ ] Combinaciones de tres o más tablas.
- [ ] Funciones de agregación:
  - [ ] COUNT.
  - [ ] SUM.
  - [ ] AVG.
  - [ ] MIN.
  - [ ] MAX.
- [ ] Subconsultas y expresiones de tabla comunes.
- [ ] Funciones de ventana, como:
  - [ ] ROW_NUMBER.
  - [ ] RANK.
  - [ ] DENSE_RANK.
  - [ ] LAG.
  - [ ] LEAD.
  - [ ] SUM OVER.
  - [ ] AVG OVER.
- [ ] Al menos cinco vistas SQL.
- [ ] Al menos 20 procedimientos almacenados.
- [ ] Al menos cinco triggers.
- [ ] Transacciones con COMMIT y ROLLBACK.
- [ ] Manejo de excepciones y validaciones.
- [ ] Consultas entre PostgreSQL y MongoDB coordinadas desde la aplicación.
- [ ] Cálculos relevantes para el problema.
- [ ] Generación de reportes.
- [ ] Tableros con Highcharts.
- [ ] Autenticación y autorización por roles.
- [ ] Bitácora de operaciones realizadas por los usuarios.
- [ ] Datos de prueba suficientes para demostrar el funcionamiento.
- [ ] Respaldo y recuperación de las bases de datos.
- [ ] Documentación técnica y manual de usuario.
- [ ] Video demostrativo en youtube
- [ ] Sistema público en la nube y en ubiquitous

---

## 5. Sugerencia para el desarrollo durante el semestre

### Primer parcial

- [ ] Análisis del problema.
- [ ] Identificación de actores y casos de uso.
- [ ] Diseño de arquitectura.
- [ ] Diagrama entidad-relación.
- [ ] Modelo documental.
- [ ] Normalización.
- [ ] Diccionario de datos.
- [ ] Prototipo de interfaces.
- [ ] Configuración de PostgreSQL y MongoDB.
- [ ] Creación inicial del proyecto Flask.

### Segundo parcial

- [ ] Implementación de autenticación.
- [ ] CRUD de pacientes, médicos y consultas.
- [ ] Conexión con PostgreSQL.
- [ ] Conexión con MongoDB.
- [ ] Implementación de procedimientos almacenados.
- [ ] Implementación de vistas.
- [ ] Consultas con todos los tipos de JOIN.
- [ ] Carga de datos de prueba.

### Tercer parcial

- [ ] Flujo de transcripción y nota SOAP.
- [ ] Control de versiones.
- [ ] Triggers de auditoría.
- [ ] Reportes.
- [ ] Tableros con Highcharts.
- [ ] Seguridad por roles.
- [ ] Pruebas funcionales.
- [ ] Despliegue preliminar en Google Cloud.

### Entrega final

- [ ] Aplicación pública en la nube y en ubiquitous.
- [ ] Bases de datos operativas en la nube y en ubiquitous..
- [ ] Flujo completo de consulta.
- [ ] Procedimientos, funciones, vistas y triggers.
- [ ] Tablero ejecutivo.
- [ ] Reportes descargables.
- [ ] Pruebas.
- [ ] Manual técnico.
- [ ] Manual de usuario y video en youtube.
- [ ] Presentación y demostración final.

---

## 6. Análisis base del proyecto

### 7. Salud mental con seguimiento terapéutico asistido por IA

#### 7.1 Comprensión del problema

El seguimiento terapéutico comienza antes de la primera sesión. Primero debe registrarse al paciente y asignarle un identificador único. Este identificador permitirá relacionar:

- Datos personales.
- Terapeuta responsable.
- Citas.
- Sesiones.
- Objetivos.
- Cuestionarios.
- Bitácoras.
- Resultados.
- Notas.
- Plan terapéutico.

Después se asigna un terapeuta. La asignación debe tener una fecha de inicio y puede finalizar o cambiar. No todos los terapeutas deben tener acceso a todos los pacientes. Cada terapeuta únicamente debería consultar a los pacientes que tiene asignados. Posteriormente se crea un plan terapéutico. Este plan puede tener varios objetivos, por ejemplo:

- Mejorar adherencia.
- Desarrollar habilidades.
- Reducir una conducta.
- Aumentar participación.
- Mejorar hábitos.
- Dar seguimiento a bienestar emocional.

Cada objetivo debe ser medible y debe tener un estado. Después se programan sesiones. En cada sesión se debe registrar qué ocurrió, qué actividades se realizaron, qué acuerdos se establecieron y cómo avanzó el paciente. Además, pueden aplicarse cuestionarios en diferentes momentos. El sistema debe guardar cada aplicación por separado para poder comparar los resultados longitudinalmente.

#### 7.2 Secuencia lógica del proceso

1. Se registra el paciente.
2. Se genera un identificador único.
3. Se registra el terapeuta.
4. Se asigna el paciente al terapeuta.
5. Se crea el plan terapéutico.
6. Se definen objetivos.
7. Se programa una sesión.
8. El paciente asiste.
9. El terapeuta abre la sesión.
10. Registra actividades.
11. Aplica instrumentos cuando corresponda.
12. Guarda respuestas.
13. Calcula resultados.
14. Registra notas.
15. Actualiza el avance de objetivos.
16. Establece tareas o acuerdos.
17. Cierra la sesión.
18. Programa la siguiente sesión.
19. El sistema actualiza tendencias.
20. Se generan reportes de seguimiento.

#### 7.3 Información que debe capturarse

**Paciente**

- Identificador.
- Datos personales.
- Datos de contacto.
- Fecha de registro.
- Estado.
- Contacto de emergencia.
- Consentimientos.

**Terapeuta**

- Identificador.
- Nombre.
- Área.
- Datos profesionales.
- Estado.

**Asignación**

- Paciente.
- Terapeuta.
- Fecha de inicio.
- Fecha de finalización.
- Motivo.
- Estado.

**Plan terapéutico**

- Fecha de inicio.
- Objetivo general.
- Estado.
- Fecha de revisión.
- Responsable.

**Objetivos**

- Descripción.
- Indicador.
- Meta.
- Valor inicial.
- Valor actual.
- Fecha objetivo.
- Estado.
- Porcentaje de avance.

**Sesión**

- Fecha.
- Hora.
- Duración.
- Modalidad.
- Motivo.
- Actividades.
- Observaciones.
- Acuerdos.
- Próxima acción.
- Estado.

**Cuestionario**

- Nombre.
- Versión.
- Preguntas.
- Opciones.
- Reglas de puntuación.
- Interpretación académica.

**Aplicación del cuestionario**

- Paciente.
- Fecha.
- Sesión.
- Respuestas.
- Puntuación.
- Resultado.
- Responsable.

**Bitácora emocional**

- Fecha.
- Estado reportado.
- Intensidad.
- Comentario.
- Situación relacionada.
- Etiquetas.

#### 7.4 Razonamiento ingenieril

El ingeniero debe representar un proceso longitudinal. Esto significa que la información no se analiza únicamente en un momento, sino a lo largo del tiempo. Debe ser posible responder:

- [ ] ¿Cuántas sesiones ha tenido el paciente?
- [ ] ¿Cuándo fue la última?
- [ ] ¿Qué objetivos siguen activos?
- [ ] ¿Cuál era el valor inicial?
- [ ] ¿Cuál es el valor actual?
- [ ] ¿Qué cuestionarios se han aplicado?
- [ ] ¿Cómo han cambiado las puntuaciones?
- [ ] ¿Qué actividades se realizaron?
- [ ] ¿Qué acuerdos siguen pendientes?
- [ ] ¿Qué usuario consultó o modificó la información?

El ingeniero también debe separar:

- Información administrativa.
- Información clínica.
- Información flexible.
- Información de auditoría.

Las sesiones, asignaciones y planes tienen relaciones claras y deben almacenarse en PostgreSQL. Las notas extensas, cuestionarios variables, respuestas abiertas y bitácoras pueden almacenarse en MongoDB.

#### 7.5 Algoritmos que podrían desarrollarse

**Algoritmo de generación de identificador**, el paciente debe recibir un identificador que no revele directamente sus datos personales. Ejemplo conceptual: `PAC-2026-000125`. Debe existir una secuencia controlada para evitar duplicados.

**Algoritmo de puntuación de cuestionarios**, cada cuestionario puede definir:

- Preguntas.
- Opciones.
- Valor de cada opción.
- Fórmula.
- Rango.

El algoritmo debe recorrer las respuestas, sumar valores y guardar el resultado.

**Algoritmo de cambio longitudinal**, debe comparar:

- Primera aplicación.
- Aplicación anterior.
- Aplicación actual.

Puede calcular:

- Cambio absoluto.
- Cambio porcentual.
- Tendencia.
- Promedio.
- Variación.

**Algoritmo de avance de objetivos**, ejemplo: Porcentaje de avance =

```
(valor actual − valor inicial) / (meta − valor inicial) × 100.
```

Debe manejar casos en los que la meta sea disminuir un indicador.

**Algoritmo de adherencia**, puede calcularse con:

- Sesiones programadas.
- Sesiones asistidas.
- Sesiones canceladas.
- Sesiones no presentadas.

```
Adherencia = sesiones asistidas / sesiones programadas × 100.
```

**Algoritmo de resumen de sesión**, puede generar un borrador basado en campos estructurados:

- Objetivo trabajado.
- Actividad realizada.
- Observación.
- Avance.
- Acuerdo.
- Próxima acción.

El terapeuta deberá revisar el resumen antes de aprobarlo.

**Algoritmo de detección de pendientes**, el sistema puede identificar:

- Sesiones sin cerrar.
- Objetivos sin revisar.
- Cuestionarios pendientes.
- Acuerdos vencidos.
- Pacientes sin sesión reciente.
- Planes que requieren actualización.

#### 7.6 Actividades que podrían automatizarse

- Generación del identificador.
- Asignación de permisos.
- Recordatorio de sesiones.
- Cambio de estado de citas.
- Aplicación digital de cuestionarios.
- Cálculo de puntuaciones.
- Actualización del porcentaje de avance.
- Generación de gráficas.
- Identificación de pendientes.
- Creación de resúmenes preliminares.
- Auditoría de accesos.
- Bloqueo de sesiones cerradas.
- Creación de reportes anonimizados.

#### 7.7 Aplicación de la tecnología

**PostgreSQL**

Debe almacenar:

- Usuarios.
- Roles.
- Pacientes.
- Terapeutas.
- Asignaciones.
- Citas.
- Sesiones.
- Planes.
- Objetivos.
- Estados.
- Consentimientos.
- Auditoría.

**MongoDB**

Debe almacenar:

- Cuestionarios.
- Preguntas.
- Respuestas.
- Bitácoras.
- Notas extensas.
- Resúmenes.
- Versiones.
- Contenido flexible.

**Flask**

Debe controlar:

- Inicio de sesión.
- Roles.
- Acceso a pacientes.
- Formularios.
- Sesiones.
- Cuestionarios.
- Reportes.
- Integración de las bases de datos.

**Highcharts**

Puede mostrar:

- Evolución de puntuaciones.
- Cumplimiento de objetivos.
- Sesiones por mes.
- Adherencia.
- Estado de los planes.
- Cuestionarios aplicados.
- Indicadores emocionales agregados.

---

## 7. Razonamiento ingenieril para la solución de proyectos

### Enfoque general para todos los proyectos

Antes de diseñar tablas, colecciones o interfaces, cada equipo deberá analizar el proyecto mediante la siguiente secuencia lógica:

1. Identificar quiénes participan en el proceso real.
2. Determinar qué actividad inicia el proceso.
3. Identificar qué información debe capturarse.
4. Determinar qué información cambia con el tiempo.
5. Definir qué decisiones deben tomar los usuarios.
6. Identificar qué decisiones pueden apoyarse mediante algoritmos.
7. Determinar qué actividades pueden automatizarse.
8. Definir qué información debe ser estructurada y almacenarse en PostgreSQL.
9. Definir qué información es variable, extensa o semiestructurada y debe almacenarse en MongoDB.
10. Diseñar la lógica de negocio mediante procedimientos almacenados, funciones, vistas y triggers.
11. Diseñar los reportes y tableros que permitan tomar decisiones.
12. Implementar la aplicación web y publicarla en Google Cloud Platform.

La tecnología debe utilizarse después de comprender el problema. No se trata únicamente de crear formularios, sino de representar correctamente un proceso real mediante datos, reglas, algoritmos y automatizaciones.

### Preguntas por módulo

Para cada módulo del proyecto, el equipo deberá responder las siguientes preguntas.

#### 1. ¿Quién realiza la actividad?

Ejemplos:

- Médico.
- Terapeuta.
- Paciente.
- Coordinador.
- Investigador.
- Administrador.
- Hospital.
- Dispositivo.

#### 2. ¿Qué evento inicia la actividad?

Ejemplos:

- Se programa una cita.
- Llega una medición.
- Se recibe un recurso.
- Se crea una solicitud.
- Se aplica un cuestionario.
- Se carga una propuesta.

#### 3. ¿Qué datos se necesitan?

Se deberán identificar:

- Datos obligatorios.
- Datos opcionales.
- Catálogos.
- Fechas.
- Estados.
- Relaciones.
- Documentos.
- Archivos.
- Historiales.

#### 4. ¿Qué validaciones se requieren?

Ejemplos:

- Evitar duplicados.
- Verificar permisos.
- Verificar estados.
- Validar rangos.
- Validar fechas.
- Validar unidades.
- Validar relaciones.
- Validar consentimiento.

#### 5. ¿Qué reglas de negocio deben aplicarse?

Ejemplos:

- Una nota firmada no puede modificarse.
- Un dispositivo no puede estar asignado a dos pacientes.
- Una unidad vencida no puede reservarse.
- Un terapeuta solo puede consultar pacientes asignados.
- Una transacción no puede procesarse sin consentimiento.
- Un experimento cerrado no puede modificarse.

#### 6. ¿Qué actividades pueden automatizarse?

Se debe analizar si el sistema puede:

- Calcular.
- Clasificar.
- Detectar.
- Priorizar.
- Generar.
- Alertar.
- Comparar.
- Resumir.
- Asignar.
- Cambiar estados.
- Registrar auditoría.

#### 7. ¿Qué algoritmo se necesita?

Cada algoritmo debe documentar:

- Entradas.
- Proceso.
- Fórmula.
- Condiciones.
- Salidas.
- Casos excepcionales.
- Ejemplo de ejecución.

#### 8. ¿Dónde debe almacenarse la información?

**PostgreSQL**

Debe utilizarse cuando:

- Existen relaciones claras.
- Se requiere integridad referencial.
- Se necesita una transacción.
- Hay estados controlados.
- Existen catálogos.
- Se requieren joins.
- Se deben evitar inconsistencias.

**MongoDB**

Debe utilizarse cuando:

- La estructura puede variar.
- Existen documentos extensos.
- Se almacenan versiones.
- Existen arreglos y objetos anidados.
- Se reciben documentos JSON.
- Se almacenan series de eventos.
- Se requiere conservar el documento original.

#### 9. ¿Qué debe visualizar el usuario?

Cada pantalla debe responder una necesidad. No se deberá crear una pantalla únicamente porque existe una tabla. Ejemplos:

- El médico necesita ver el resumen de un paciente.
- El terapeuta necesita ver el avance longitudinal.
- El coordinador necesita ver inventarios críticos.
- El administrador necesita revisar errores.
- El investigador necesita comparar candidatos.
- El profesional necesita revisar alertas.

#### 10. ¿Qué decisiones debe apoyar el sistema?

El sistema debe presentar información útil para decidir, por ejemplo:

- Qué paciente requiere seguimiento.
- Qué alerta debe atenderse primero.
- Qué unidad debe reservarse.
- Qué candidato debe evaluarse.
- Qué recurso tiene errores.
- Qué nota está pendiente.
- Qué objetivo no presenta avance.

---

## 8. Documento de evidencia de razonamiento ingenieril (entregable)

Cada equipo deberá de entregar un documento con la evidencia de razonamiento ingenieril, éste documento deberá incluir:

- [ ] Descripción del proceso real.
- [ ] Actores.
- [ ] Flujo de actividades.
- [ ] Eventos que inician cada proceso.
- [ ] Datos capturados.
- [ ] Estados de cada entidad.
- [ ] Reglas de negocio.
- [ ] Validaciones.
- [ ] Algoritmos.
- [ ] Fórmulas.
- [ ] Automatizaciones.
- [ ] Casos excepcionales.
- [ ] Distribución de datos entre PostgreSQL y MongoDB.
- [ ] Procedimientos almacenados.
- [ ] Funciones.
- [ ] Triggers.
- [ ] Vistas.
- [ ] Consultas con joins.
- [ ] Tableros.
- [ ] Reportes.
- [ ] Arquitectura en Google Cloud Platform.
- [ ] Pruebas.
- [ ] Riesgos.
- [ ] Limitaciones.
- [ ] Consideraciones éticas y de privacidad.
