# Pruebas funcionales de la aplicacion: entra como cada rol y revisa que cada pagina responda
# lo esperado (permisos, validaciones y manejo de errores). No guarda nada en las bases: solo
# lee o intenta operaciones que deben rechazarse.
#
#   source alma.env
#   python3 pruebas_app.py
#
# Usa el cliente de pruebas de Flask (app.test_client()): simula el navegador sin abrir un
# servidor, y session_transaction() pone el usuario en la sesion como si hubiera hecho login.
import re
import app

cliente = app.app.test_client()
resultados = []


def entrar(id_usuario, usuario, rol, id_terapeuta):
  with cliente.session_transaction() as sesion:
    sesion.clear()
    sesion['id_usuario'] = id_usuario
    sesion['usuario'] = usuario
    sesion['rol'] = rol
    sesion['id_terapeuta'] = id_terapeuta


def mensajes(respuesta):
  return ' | '.join(re.findall(r'class="flash \w+">([^<]+)', respuesta.get_data(as_text=True)))


def revisar(descripcion, cumple, detalle=''):
  resultados.append(cumple)
  print(('OK    ' if cumple else 'FALLA ') + descripcion + ('  [' + detalle + ']' if detalle else ''))


print('--- Sin iniciar sesion')
revisar('La pagina de login abre', cliente.get('/login').status_code == 200)
r = cliente.get('/pacientes')
revisar('Sin sesion, /pacientes manda al login', r.status_code == 302 and '/login' in r.headers['Location'])

print('--- Recepcion')
entrar(2, 'recepcion', 'recepcion', None)
r = cliente.get('/pacientes')
revisar('Ve la lista completa de pacientes', r.status_code == 200 and r.get_data(as_text=True).count('/expediente/') >= 40)
for ruta in ['/tablero', '/bitacora', '/consultas', '/reporte_sesiones', '/insertar_terapeuta']:
  revisar('No entra a ' + ruta, cliente.get(ruta).status_code == 302)
r = cliente.get('/expediente/1')
revisar('En el expediente no ve informacion clinica', 'Plan terapéutico' not in r.get_data(as_text=True))
r = cliente.post('/registra', data=dict(nombres='Prueba', apellidos='Futuro', fecha_nacimiento='2999-01-01', genero='',
                                         email='', telefono='', direccion='', contacto_emergencia='',
                                         telefono_emergencia='', id_terapeuta='1'), follow_redirects=True)
revisar('Rechaza fecha de nacimiento futura', 'no puede ser futura' in mensajes(r), mensajes(r))

print('--- Terapeuta (preyes1, terapeuta 1)')
entrar(3, 'preyes1', 'terapeuta', 1)
r = cliente.get('/pacientes')
revisar('Solo ve a sus 5 pacientes', r.get_data(as_text=True).count('/expediente/') == 5)
revisar('Abre el expediente de su paciente (3)', cliente.get('/expediente/3').status_code == 200)
r = cliente.get('/expediente/1', follow_redirects=True)
revisar('No abre el expediente de otro terapeuta (1)', 'Solo puedes ver el expediente' in mensajes(r), mensajes(r))
r = cliente.get('/sesion/1', follow_redirects=True)
revisar('No abre una sesion de otro terapeuta', 'Solo puedes ver tus propias sesiones' in mensajes(r), mensajes(r))
revisar('Abre el cuestionario de su paciente', cliente.get('/cuestionario/3/EBE-S').status_code == 200)
r = cliente.post('/aplica_cuestionario', data=dict(id_paciente='3', clave='EBE-S', id_sesion='', p1='1'), follow_redirects=True)
revisar('Rechaza un cuestionario incompleto', 'Contesta todas las preguntas' in mensajes(r), mensajes(r))
r = cliente.post('/registra_bitacora_emocional', data=dict(id_paciente='3', estado='Ansioso', intensidad='15',
                                                            situacion='', etiquetas='', comentario=''), follow_redirects=True)
revisar('Rechaza intensidad emocional fuera de 1 a 10', 'intensidad del 1 al 10' in mensajes(r), mensajes(r))
revisar('No entra al tablero', cliente.get('/tablero').status_code == 302)

print('--- Administrador')
entrar(1, 'admin', 'administrador', None)
r = cliente.get('/tablero')
revisar('El tablero abre con 4 graficas', r.status_code == 200 and r.get_data(as_text=True).count('Highcharts.chart(') == 4)
r = cliente.get('/reporte_sesiones?fecha_inicial=2026-01-01&fecha_final=2026-12-31')
texto = r.get_data(as_text=True)
revisar('Descarga el reporte de sesiones en CSV', r.mimetype == 'text/csv' and 'attachment' in r.headers['Content-Disposition'])
revisar('El reporte no trae nombres de pacientes', 'Mariana' not in texto and 'PAC-2026-' in texto)
revisar('Descarga el reporte de adherencia', cliente.get('/reporte_adherencia').mimetype == 'text/csv')
revisar('La bitacora abre', cliente.get('/bitacora').status_code == 200)
for consulta in app.CONSULTAS:
  revisar('Consulta ' + consulta[1], cliente.get('/consultas?v=' + consulta[0]).status_code == 200)
revisar('Una consulta que no esta en la lista da 404', cliente.get('/consultas?v=pacientes').status_code == 404)
revisar('Un expediente que no existe da 404', cliente.get('/expediente/99999').status_code == 404)

print()
print(str(sum(resultados)) + ' de ' + str(len(resultados)) + ' pruebas correctas')
