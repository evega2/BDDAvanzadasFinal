// ALMA · validaciones en el navegador.
// Ayudan a corregir antes de enviar, pero no sustituyen las del servidor:
// Flask y los stored procedures vuelven a validar todo.

// Fecha de hoy y fecha-hora actual en el formato de los <input> (YYYY-MM-DD y YYYY-MM-DDTHH:MM)
function hoy() {
  const d = new Date();
  d.setMinutes(d.getMinutes() - d.getTimezoneOffset());
  return d.toISOString().slice(0, 10);
}

function ahora() {
  const d = new Date();
  d.setMinutes(d.getMinutes() - d.getTimezoneOffset());
  return d.toISOString().slice(0, 16);
}

// Muestra el error debajo del campo y lo marca en rojo
function marcarError(campo, mensaje) {
  campo.classList.add('invalido');
  const aviso = document.createElement('p');
  aviso.className = 'error-campo';
  aviso.textContent = mensaje;
  campo.insertAdjacentElement('afterend', aviso);
}

function limpiarErrores(formulario) {
  formulario.querySelectorAll('.error-campo').forEach(function (aviso) { aviso.remove(); });
  formulario.querySelectorAll('.invalido').forEach(function (campo) { campo.classList.remove('invalido'); });
}

// Un telefono tiene de 7 a 20 caracteres: digitos, espacios, +, - y parentesis
// (la misma regla que telefono_valido en app.py)
function telefonoValido(telefono) {
  if (telefono.length < 7 || telefono.length > 20) {
    return false;
  }
  for (const caracter of telefono) {
    if ('0123456789 +()-'.indexOf(caracter) === -1) {
      return false;
    }
  }
  return true;
}

// Revisa los campos del formulario segun su nombre. Regresa true si todo esta bien.
function validarFormulario(formulario) {
  limpiarErrores(formulario);
  let valido = true;

  function error(campo, mensaje) {
    marcarError(campo, mensaje);
    valido = false;
  }

  // Textos obligatorios que solo traen espacios
  formulario.querySelectorAll('input[type=text][required], textarea[required]').forEach(function (campo) {
    if (campo.value.trim() === '') {
      error(campo, 'Este campo es obligatorio.');
    }
  });

  const nacimiento = formulario.elements['fecha_nacimiento'];
  if (nacimiento && nacimiento.value && nacimiento.value > hoy()) {
    error(nacimiento, 'La fecha de nacimiento no puede ser futura.');
  }

  ['telefono', 'telefono_emergencia'].forEach(function (nombre) {
    const campo = formulario.elements[nombre];
    if (campo && campo.value.trim() !== '' && !telefonoValido(campo.value.trim())) {
      error(campo, 'Solo dígitos, espacios, +, - y paréntesis (7 a 20 caracteres).');
    }
  });

  // Fecha y hora de una sesion: no en el pasado (al editar, solo si se cambio)
  const fechaHora = formulario.elements['fecha_hora'];
  if (fechaHora && fechaHora.value && fechaHora.value !== fechaHora.dataset.original && fechaHora.value < ahora()) {
    error(fechaHora, 'La sesión no puede quedar en el pasado.');
  }

  ['fecha_revision', 'fecha_objetivo'].forEach(function (nombre) {
    const campo = formulario.elements[nombre];
    if (campo && campo.value && campo.value < hoy()) {
      error(campo, 'La fecha no puede estar en el pasado.');
    }
  });

  const inicial = formulario.elements['valor_inicial'];
  const meta = formulario.elements['valor_meta'];
  if (inicial && meta && inicial.value !== '' && Number(inicial.value) === Number(meta.value)) {
    error(meta, 'La meta debe ser distinta del valor inicial.');
  }

  // Si se escribe un usuario al registrar un terapeuta, la contraseña es obligatoria
  const usuario = formulario.elements['usuario'];
  const contrasena = formulario.elements['contrasena'];
  if (usuario && contrasena && formulario.id === 'formTerapeuta' &&
      usuario.value.trim() !== '' && contrasena.value.length < 8) {
    error(contrasena, 'Para crear el usuario escribe una contraseña de al menos 8 caracteres.');
  }

  const nueva = formulario.elements['nueva'];
  const confirmacion = formulario.elements['confirmacion'];
  if (nueva && confirmacion && nueva.value !== confirmacion.value) {
    error(confirmacion, 'No coincide con la nueva contraseña.');
  }

  return valido;
}

document.addEventListener('DOMContentLoaded', function () {
  // Limites en los calendarios del navegador
  document.querySelectorAll('input[name=fecha_nacimiento]').forEach(function (campo) {
    campo.max = hoy();
  });
  document.querySelectorAll('input[name=fecha_revision], input[name=fecha_objetivo]').forEach(function (campo) {
    campo.min = hoy();
  });

  document.querySelectorAll('form[method=POST], form[method=post]').forEach(function (formulario) {
    formulario.addEventListener('submit', function (evento) {
      if (!validarFormulario(formulario)) {
        evento.preventDefault();
        return;
      }

      // Confirmaciones: data-confirmar="mensaje" en el <form>
      if (formulario.dataset.confirmar && !confirm(formulario.dataset.confirmar)) {
        evento.preventDefault();
        return;
      }

      // Cerrar una sesion no se puede deshacer
      if (formulario.hasAttribute('data-estado-sesion') && formulario.elements['estado'].value === 'cerrada' &&
          !confirm('Al cerrar la sesión queda registrada como realizada y ya no se podrá modificar. ¿Cerrar la sesión?')) {
        evento.preventDefault();
      }
    });
  });
});
