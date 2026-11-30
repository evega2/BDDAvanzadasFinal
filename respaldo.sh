#!/bin/bash
# Respaldo de las dos bases de ALMA en ~/respaldos/<fecha y hora>/
#
# Uso (en la VM):
#   cd ~/Proyectos/ProyectoFinal && source alma.env && ./respaldo.sh
#
# Recuperacion:
#   PostgreSQL, en una base vacia:
#     psql -h <host> -U terapia_user -d <base_vacia> -f ~/respaldos/<fecha>/postgres_<base>.sql
#   MongoDB (--drop reemplaza las colecciones que ya existan):
#     mongorestore --uri="$MONGO_URI" --drop ~/respaldos/<fecha>/mongo
set -e

# Hora de Mexico en el nombre de la carpeta (la VM usa UTC)
CARPETA=~/respaldos/$(TZ=America/Monterrey date +%Y-%m-%d_%H%M)
mkdir -p "$CARPETA"

# PostgreSQL: pg_dump genera un archivo .sql con las tablas, los datos, los procedimientos,
# las funciones, las vistas y los triggers
PGPASSWORD="$DB_PASSWORD" pg_dump -h "$DB_HOST" -p "${DB_PORT:-5432}" -U "$DB_USER" -d "$DB_NAME" \
  > "$CARPETA/postgres_$DB_NAME.sql"

# MongoDB: mongodump guarda cada coleccion de la base en un archivo .bson
mongodump --quiet --uri="$MONGO_URI" --db="$MONGO_DB" --out="$CARPETA/mongo"

echo "Respaldo listo en $CARPETA"
ls -la "$CARPETA" "$CARPETA/mongo/$MONGO_DB"
