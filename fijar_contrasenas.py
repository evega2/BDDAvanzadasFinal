# Fija la contraseña de los usuarios de ALMA (guarda solo el hash, nunca la contraseña).
#
#   python3 fijar_contrasenas.py              todos los usuarios con la misma contraseña
#   python3 fijar_contrasenas.py admin preyes1    solo esos usuarios
#
# La contraseña se pide en pantalla (no se ve al escribirla) o se toma de ALMA_PASSWORD.
# Usa las mismas variables DB_* que app.py.
import os
import sys
import getpass
import psycopg
from werkzeug.security import generate_password_hash

conexion = psycopg.connect(
  host=os.environ.get('DB_HOST', 'localhost'),
  dbname=os.environ.get('DB_NAME', 'terapia'),
  user=os.environ.get('DB_USER', 'terapia_user'),
  password=os.environ['DB_PASSWORD']
)
cur = conexion.cursor()

usuarios = sys.argv[1:]
if not usuarios:
  cur.execute("CALL sp_obtenerusuarios(NULL)")
  cur.execute("FETCH ALL FROM cursor_usuarios")
  for usuario in cur.fetchall():
    usuarios.append(usuario[1])

contrasena = os.environ.get('ALMA_PASSWORD')
if not contrasena:
  contrasena = getpass.getpass('Contraseña para ' + str(len(usuarios)) + ' usuario(s): ')
  if contrasena != getpass.getpass('Repítela: '):
    sys.exit('Las contraseñas no coinciden.')
if len(contrasena) < 8:
  sys.exit('La contraseña debe tener al menos 8 caracteres.')

for usuario in usuarios:
  # cada usuario recibe su propio hash (con su propia sal), aunque la contraseña sea la misma
  cur.execute("CALL sp_cambiacontrasena(%s, %s)", (usuario, generate_password_hash(contrasena)))
  print('Contraseña fijada para', usuario)

conexion.commit()
cur.close()
conexion.close()
