CREATE ROLE terapia_user WITH LOGIN PASSWORD :'clave';

CREATE DATABASE terapia OWNER terapia_user;

\c terapia
ALTER SCHEMA public OWNER TO terapia_user;
