CREATE ROLE terapia_user WITH LOGIN PASSWORD :'clave';

CREATE DATABASE terapia OWNER terapia_user;

-- Las fechas se guardan con la hora de Mexico; sin esto la base usa la hora del servidor
-- (UTC en Google Cloud) y una sesion de hoy en la tarde podria salir como "en el pasado"
ALTER DATABASE terapia SET timezone TO 'America/Monterrey';

\c terapia
ALTER SCHEMA public OWNER TO terapia_user;
