-- =====================================================================
-- 01_crear_bd.sql
-- Crea el rol y la base de datos del proyecto.
-- Se ejecuta UNA vez, como superusuario:
--     sudo -u postgres psql -f 01_crear_bd.sql
-- =====================================================================

-- El rol va primero: la base de datos necesita un dueño que ya exista
CREATE ROLE terapia_user WITH LOGIN PASSWORD 'terapia2026';

CREATE DATABASE terapia OWNER terapia_user;

-- En PostgreSQL 15+ ser dueño de la base no da permisos sobre el
-- esquema public, hay que dárselo explícitamente
\c terapia
ALTER SCHEMA public OWNER TO terapia_user;
