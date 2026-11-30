// Datos de MongoDB para ALMA (base "alma").
// Se corre con mongosh, despues de cargar PostgreSQL (usa los mismos id_paciente):
//   mongosh alma mongo/datos.js
//
// MongoDB guarda lo clinico y variable: cada cuestionario tiene distinto numero de preguntas
// y opciones, las respuestas cambian de forma y las notas tienen versiones. Por eso va en
// documentos y no en tablas.
//
// Al inicio se borran las colecciones para poder correr el script otra vez.

db.cuestionarios.drop();
db.aplicaciones_cuestionario.drop();
db.bitacoras_emocionales.drop();
db.notas_sesion.drop();


// ---------------------------------------------------------------------------------------------
// 1. cuestionarios: el instrumento (nombre, version, preguntas, opciones con su valor y rangos).
//    Son SIMULADOS, con fines academicos: no son instrumentos clinicos validados.
// ---------------------------------------------------------------------------------------------
const frecuencia = [
  { texto: "Nunca", valor: 0 },
  { texto: "Algunos días", valor: 1 },
  { texto: "Más de la mitad de los días", valor: 2 },
  { texto: "Casi todos los días", valor: 3 }
];

const cantidad = [
  { texto: "Nada", valor: 0 },
  { texto: "Poco", valor: 1 },
  { texto: "Bastante", valor: 2 },
  { texto: "Mucho", valor: 3 }
];

db.cuestionarios.insertOne({
  _id: "EBE-S",
  nombre: "Escala de Bienestar Emocional (simulada)",
  version: "1.0",
  descripcion: "En las últimas dos semanas, ¿con qué frecuencia le ha pasado lo siguiente?",
  direccion: "menor_es_mejor",
  puntuacion_maxima: 18,
  cambio_relevante: 4,
  preguntas: [
    { numero: 1, texto: "Me he sentido triste o desanimado", opciones: frecuencia },
    { numero: 2, texto: "He tenido poco interés en mis actividades", opciones: frecuencia },
    { numero: 3, texto: "Me ha costado dormir o he dormido de más", opciones: frecuencia },
    { numero: 4, texto: "Me he sentido cansado o sin energía", opciones: frecuencia },
    { numero: 5, texto: "Me ha costado concentrarme", opciones: frecuencia },
    { numero: 6, texto: "Me he sentido preocupado sin poder controlarlo", opciones: frecuencia }
  ],
  rangos: [
    { minimo: 0,  maximo: 4,  resultado: "Malestar mínimo" },
    { minimo: 5,  maximo: 9,  resultado: "Malestar leve" },
    { minimo: 10, maximo: 14, resultado: "Malestar moderado" },
    { minimo: 15, maximo: 18, resultado: "Malestar alto" }
  ],
  interpretacion_academica: "Escala simulada con fines académicos. La suma de las respuestas va de 0 a 18; un número más bajo indica menos malestar. No sirve para diagnosticar.",
  activo: true
});

db.cuestionarios.insertOne({
  _id: "EAH-S",
  nombre: "Escala de Adherencia y Hábitos (simulada)",
  version: "1.0",
  descripcion: "Desde la sesión anterior, ¿cuánto hizo lo siguiente?",
  direccion: "mayor_es_mejor",
  puntuacion_maxima: 15,
  cambio_relevante: 3,
  preguntas: [
    { numero: 1, texto: "Cumplí los acuerdos de la sesión anterior", opciones: cantidad },
    { numero: 2, texto: "Practiqué los ejercicios entre sesiones", opciones: cantidad },
    { numero: 3, texto: "Mantuve horarios regulares de sueño", opciones: cantidad },
    { numero: 4, texto: "Realicé actividad física", opciones: cantidad },
    { numero: 5, texto: "Usé estrategias para manejar el estrés", opciones: cantidad }
  ],
  rangos: [
    { minimo: 0,  maximo: 5,  resultado: "Adherencia baja" },
    { minimo: 6,  maximo: 10, resultado: "Adherencia media" },
    { minimo: 11, maximo: 15, resultado: "Adherencia alta" }
  ],
  interpretacion_academica: "Escala simulada con fines académicos. La suma va de 0 a 15; un número más alto indica mejor adherencia al plan. No es un instrumento validado.",
  activo: true
});


// ---------------------------------------------------------------------------------------------
// 2. aplicaciones_cuestionario: cada vez que se aplica un cuestionario se guarda por separado,
//    con sus respuestas, para poder comparar las puntuaciones a lo largo del tiempo.
// ---------------------------------------------------------------------------------------------

// Pacientes activos de PostgreSQL: [id_paciente, codigo_paciente, usuario del terapeuta, id_usuario]
const pacientes = [
  [1, "PAC-2026-000001", "rrodriguez6", 8], [2, "PAC-2026-000002", "hgarza7", 9],
  [3, "PAC-2026-000003", "preyes1", 3],     [4, "PAC-2026-000004", "preyes1", 3],
  [5, "PAC-2026-000005", "rrivera3", 5],    [6, "PAC-2026-000006", "agarza9", 11],
  [7, "PAC-2026-000007", "agarza9", 11],    [8, "PAC-2026-000008", "preyes1", 3],
  [9, "PAC-2026-000009", "sgarcia2", 4],    [10, "PAC-2026-000010", "sgarcia2", 4],
  [11, "PAC-2026-000011", "sgarcia2", 4],   [12, "PAC-2026-000012", "preyes1", 3],
  [13, "PAC-2026-000013", "agarza9", 11],   [14, "PAC-2026-000014", "hgarza7", 9],
  [15, "PAC-2026-000015", "lmartinez8", 10], [16, "PAC-2026-000016", "hgarza7", 9],
  [17, "PAC-2026-000017", "jdiaz5", 7],     [18, "PAC-2026-000018", "hgarza7", 9],
  [19, "PAC-2026-000019", "lmartinez8", 10], [20, "PAC-2026-000020", "lmartinez8", 10],
  [21, "PAC-2026-000021", "preyes1", 3],    [22, "PAC-2026-000022", "rrivera3", 5],
  [23, "PAC-2026-000023", "jdiaz5", 7],     [24, "PAC-2026-000024", "rrivera3", 5],
  [25, "PAC-2026-000025", "rrivera3", 5],   [26, "PAC-2026-000026", "sgarcia2", 4],
  [27, "PAC-2026-000027", "hgarza7", 9],    [28, "PAC-2026-000028", "hgarza7", 9],
  [29, "PAC-2026-000029", "rrodriguez6", 8], [30, "PAC-2026-000030", "jdiaz5", 7],
  [31, "PAC-2026-000031", "hgarza7", 9],    [32, "PAC-2026-000032", "rrivera3", 5]
];

// Fecha de hace N dias, a las 10:00
function haceDias(dias) {
  const fecha = new Date();
  fecha.setDate(fecha.getDate() - dias);
  fecha.setHours(10, 0, 0, 0);
  return fecha;
}

// Arma las respuestas de un cuestionario que suman exactamente la puntuacion pedida
function respuestasQueSuman(cuestionario, puntuacion) {
  const n = cuestionario.preguntas.length;
  const respuestas = [];
  for (let i = 0; i < n; i++) {
    let valor = Math.floor(puntuacion / n) + (i < puntuacion % n ? 1 : 0);
    if (valor > 3) valor = 3;
    const pregunta = cuestionario.preguntas[i];
    respuestas.push({
      numero: pregunta.numero,
      pregunta: pregunta.texto,
      respuesta: pregunta.opciones[valor].texto,
      valor: valor
    });
  }
  return respuestas;
}

// El resultado es el rango donde cae la puntuacion
function resultadoDe(cuestionario, puntuacion) {
  for (const rango of cuestionario.rangos) {
    if (puntuacion >= rango.minimo && puntuacion <= rango.maximo) return rango.resultado;
  }
  return "Fuera de rango";
}

const ebe = db.cuestionarios.findOne({ _id: "EBE-S" });
const eah = db.cuestionarios.findOne({ _id: "EAH-S" });

for (const [id_paciente, codigo, usuario, id_usuario] of pacientes) {
  // EBE-S: 4 aplicaciones, una cada 3 semanas. La mayoria mejora (baja 2 puntos cada vez);
  // 1 de cada 5 empeora 4 puntos cada vez, lo que llega al umbral de "cambio relevante".
  const empeora = id_paciente % 5 === 0;
  const inicio = 10 + (id_paciente % 6);              // entre 10 y 15
  for (let k = 0; k < 4; k++) {
    let puntuacion = empeora ? inicio - 8 + 4 * k : inicio - 2 * k - (id_paciente % 2);
    if (puntuacion < 0) puntuacion = 0;
    if (puntuacion > 18) puntuacion = 18;
    db.aplicaciones_cuestionario.insertOne({
      id_paciente: id_paciente,
      codigo_paciente: codigo,
      id_sesion: null,
      cuestionario: ebe._id,
      nombre: ebe.nombre,
      version: ebe.version,
      fecha: haceDias(68 - 21 * k),
      respuestas: respuestasQueSuman(ebe, puntuacion),
      puntuacion: puntuacion,
      puntuacion_maxima: ebe.puntuacion_maxima,
      resultado: resultadoDe(ebe, puntuacion),
      responsable: usuario,
      id_usuario: id_usuario
    });
  }

  // EAH-S: 3 aplicaciones, una al mes; la adherencia sube en la mayoria.
  for (let k = 0; k < 3; k++) {
    let puntuacion = 5 + (id_paciente % 4) + (empeora ? -k : 2 * k);
    if (puntuacion < 0) puntuacion = 0;
    db.aplicaciones_cuestionario.insertOne({
      id_paciente: id_paciente,
      codigo_paciente: codigo,
      id_sesion: null,
      cuestionario: eah._id,
      nombre: eah.nombre,
      version: eah.version,
      fecha: haceDias(62 - 28 * k),
      respuestas: respuestasQueSuman(eah, puntuacion),
      puntuacion: puntuacion,
      puntuacion_maxima: eah.puntuacion_maxima,
      resultado: resultadoDe(eah, puntuacion),
      responsable: usuario,
      id_usuario: id_usuario
    });
  }
}



// ---------------------------------------------------------------------------------------------
// 3. bitacoras_emocionales: lo que el paciente reporta entre sesiones (estado, intensidad 1-10,
//    situacion, comentario y etiquetas). Las etiquetas son un arreglo: cada registro tiene las suyas.
// ---------------------------------------------------------------------------------------------
const estados = ["Ansioso", "Triste", "Cansado", "Tranquilo", "Contento", "Enojado"];
const situaciones = ["Trabajo", "Familia", "Escuela", "Pareja", "Salud", "Amigos"];
const etiquetas = [["trabajo", "estrés"], ["familia"], ["sueño"], ["ejercicio", "logro"], ["amigos"], ["discusión"]];

// Intensidad tipica de cada estado: los estados dificiles se reportan mas intensos
const base = { "Ansioso": 8, "Triste": 7, "Enojado": 7, "Cansado": 6, "Tranquilo": 4, "Contento": 3 };

for (const [id_paciente, codigo, usuario, id_usuario] of pacientes) {
  // 6 registros, uno por semana; la intensidad baja en los pacientes que mejoran y sube en los que empeoran
  const empeora = id_paciente % 5 === 0;
  for (let k = 0; k < 6; k++) {
    const i = (id_paciente + k) % estados.length;
    let intensidad = base[estados[i]] + (empeora ? Math.floor(k / 2) : -Math.floor(k / 3)) + (id_paciente % 2);
    if (intensidad > 10) intensidad = 10;
    if (intensidad < 1) intensidad = 1;
    db.bitacoras_emocionales.insertOne({
      id_paciente: id_paciente,
      codigo_paciente: codigo,
      fecha: haceDias(40 - 7 * k),
      estado: estados[i],
      intensidad: intensidad,
      situacion: situaciones[i],
      comentario: "Registro semanal " + (k + 1) + ": se sintió " + estados[i].toLowerCase() + " por una situación de " + situaciones[i].toLowerCase() + ".",
      etiquetas: etiquetas[i],
      registro: usuario
    });
  }
}


// ---------------------------------------------------------------------------------------------
// 4. notas_sesion: la nota SOAP de cada sesion (Subjetivo, Objetivo, Analisis, Plan) con la
//    transcripcion y todas sus versiones. La aplicacion la crea desde la pagina de la sesion;
//    aqui solo se crea la coleccion vacia.
// ---------------------------------------------------------------------------------------------
db.createCollection("notas_sesion");

print("cuestionarios: " + db.cuestionarios.countDocuments());
print("aplicaciones_cuestionario: " + db.aplicaciones_cuestionario.countDocuments());
print("bitacoras_emocionales: " + db.bitacoras_emocionales.countDocuments());
print("colecciones: " + db.getCollectionNames().sort().join(", "));
