#!/bin/bash
# Respaldo de PostgreSQL y MongoDB en ~/respaldos/<fecha>
# Uso: source alma.env && ./respaldo.sh
# Restaurar: psql -f <archivo.sql> en una base vacia / mongorestore --drop <carpeta>/mongo
set -e

# hora de Mexico (la VM usa UTC)
CARPETA=~/respaldos/$(TZ=America/Monterrey date +%Y-%m-%d_%H%M)
mkdir -p "$CARPETA"

# PostgreSQL
PGPASSWORD="$DB_PASSWORD" pg_dump -h "$DB_HOST" -p "${DB_PORT:-5432}" -U "$DB_USER" -d "$DB_NAME" \
  > "$CARPETA/postgres_$DB_NAME.sql"

# MongoDB
mongodump --quiet --uri="$MONGO_URI" --db="$MONGO_DB" --out="$CARPETA/mongo"

echo "Respaldo listo en $CARPETA"
ls -la "$CARPETA" "$CARPETA/mongo/$MONGO_DB"
