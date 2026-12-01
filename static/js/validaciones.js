// Validaciones de los formularios (el servidor vuelve a validar)

// Fecha de hoy en el formato de los <input type="date">: YYYY-MM-DD
function hoy() {
  var d = new Date();
  var mes = d.getMonth() + 1;
  var dia = d.getDate();
  if (mes < 10) {
    mes = '0' + mes;
  }
  if (dia < 10) {
    dia = '0' + dia;
  }
  return d.getFullYear() + '-' + mes + '-' + dia;
}

// Telefono: 7 a 20 caracteres, digitos, espacios, +, - y parentesis
function telefonoValido(telefono) {
  if (telefono.length < 7 || telefono.length > 20) {
    return false;
  }
  for (var i = 0; i < telefono.length; i++) {
    if ('0123456789 +()-'.indexOf(telefono[i]) == -1) {
      return false;
    }
  }
  return true;
}

// Registrar y editar paciente
function validarPaciente() {
  var nombres = document.getElementById('nombres').value.trim();
  var apellidos = document.getElementById('apellidos').value.trim();
  var nacimiento = document.getElementById('fecha_nacimiento').value;
  var telefono = document.getElementById('telefono').value.trim();
  var emergencia = document.getElementById('telefono_emergencia').value.trim();

  if (nombres == '' || apellidos == '') {
    alert('Nombres y apellidos son obligatorios.');
    return false;
  }
  if (nacimiento > hoy()) {
    alert('La fecha de nacimiento no puede ser futura.');
    return false;
  }
  if (telefono != '' && !telefonoValido(telefono)) {
    alert('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).');
    return false;
  }
  if (emergencia != '' && !telefonoValido(emergencia)) {
    alert('El teléfono de emergencia no tiene un formato válido.');
    return false;
  }
  return true;
}

// Registrar y editar terapeuta
function validarTerapeuta() {
  var nombres = document.getElementById('nombres').value.trim();
  var apellidos = document.getElementById('apellidos').value.trim();
  var cedula = document.getElementById('cedula_profesional').value.trim();
  var telefono = document.getElementById('telefono').value.trim();

  if (nombres == '' || apellidos == '' || cedula == '') {
    alert('Nombres, apellidos y cédula profesional son obligatorios.');
    return false;
  }
  if (telefono != '' && !telefonoValido(telefono)) {
    alert('El teléfono solo puede tener dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).');
    return false;
  }
  return true;
}

// Programar sesion: no puede quedar en el pasado
function validarSesion() {
  var fecha = document.getElementById('fecha_hora').value;
  if (new Date(fecha) < new Date()) {
    alert('No se puede programar una sesión en el pasado.');
    return false;
  }
  return true;
}
