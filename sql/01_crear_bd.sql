
CREATE ROLE terapia_user WITH LOGIN PASSWORD 'terapia2026';

CREATE DATABASE terapia OWNER terapia_user;

\c terapia
ALTER SCHEMA public OWNER TO terapia_user;
