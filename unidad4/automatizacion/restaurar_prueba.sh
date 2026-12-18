#!/usr/bin/env bash
# =====================================================================
# restaurar_prueba.sh — Comprueba que los últimos respaldos SE PUEDEN RESTAURAR
# (Laboratorio 4.7, paso 39). Restaura en bases de PRUEBA, nunca sobre las originales:
#   PostgreSQL: bdventas  ->  bdventas_restore      MongoDB: BDventas -> BDventas_restore
# y compara conteos, sumas e índices con el origen. Código de salida 0 = restauración válida.
# Variables: las mismas de los scripts de respaldo (MONGO_USUARIO y MONGO_CLAVE incluidas).
# =====================================================================
set -uo pipefail
PGC=${PG_CONTENEDOR:-practicaPostgres}; PGBD=${PG_BD:-bdventas}
MC=${MONGO_CONTENEDOR:-practicaMongo}; MBD=${MONGO_BD:-BDventas}
DIR=${DIR_RESPALDOS:-$(cd "$(dirname "$0")" && pwd)/respaldos}
: "${MONGO_USUARIO:?Defina MONGO_USUARIO}" "${MONGO_CLAVE:?Defina MONGO_CLAVE}"
FALLOS=0

echo "== PostgreSQL"
PGDUMP=$(ls -t "$DIR"/${PGBD}_*.dump 2>/dev/null | head -1)
if [ -z "$PGDUMP" ]; then echo "No hay respaldos de PostgreSQL en $DIR"; FALLOS=$((FALLOS+1)); else
  echo "Respaldo: $PGDUMP"
  T0=$(date +%s.%N)
  docker exec "$PGC" psql -U postgres -qc "DROP DATABASE IF EXISTS ${PGBD}_restore WITH (FORCE);" -c "CREATE DATABASE ${PGBD}_restore;"
  docker exec -i "$PGC" pg_restore -U postgres -d "${PGBD}_restore" --no-owner < "$PGDUMP"; R=$?
  printf 'pg_restore código=%s  duración=%.2f s\n' "$R" "$(echo "$(date +%s.%N) - $T0" | bc)"
  Q="SELECT count(*) || ' filas, suma importe=' || sum(importe) || ', índices=' || (SELECT count(*) FROM pg_indexes WHERE tablename='ventas') FROM ventas"
  ORIG=$(docker exec "$PGC" psql -U postgres -d "$PGBD" -Atc "$Q")
  REST=$(docker exec "$PGC" psql -U postgres -d "${PGBD}_restore" -Atc "$Q")
  echo "Origen   : $ORIG"; echo "Restaurada: $REST"
  if [ "$R" -eq 0 ] && [ "$ORIG" = "$REST" ]; then echo "RESULTADO: restauración PostgreSQL VÁLIDA"; else echo "RESULTADO: restauración PostgreSQL CON DIFERENCIAS"; FALLOS=$((FALLOS+1)); fi
fi

echo
echo "== MongoDB"
MDUMP=$(ls -t "$DIR"/${MBD}_*.archive.gz 2>/dev/null | head -1)
if [ -z "$MDUMP" ]; then echo "No hay respaldos de MongoDB en $DIR"; FALLOS=$((FALLOS+1)); else
  echo "Respaldo: $MDUMP"
  CONF="/tmp/.mongorestore_$$.yaml"
  printf 'password: "%s"\n' "$MONGO_CLAVE" | docker exec -i "$MC" sh -c "umask 077; cat > $CONF"
  docker cp "$MDUMP" "$MC:/tmp/restaurar.archive.gz" >/dev/null
  T0=$(date +%s.%N)
  docker exec "$MC" mongorestore --quiet --config="$CONF" -u "$MONGO_USUARIO" --authenticationDatabase admin \
    --gzip --archive=/tmp/restaurar.archive.gz --nsFrom="${MBD}.*" --nsTo="${MBD}_restore.*" --drop; R=$?
  printf 'mongorestore código=%s  duración=%.2f s\n' "$R" "$(echo "$(date +%s.%N) - $T0" | bc)"
  docker exec "$MC" rm -f /tmp/restaurar.archive.gz "$CONF"
  JS='const r = {}; for (const b of ["'"$MBD"'", "'"$MBD"'_restore"]) { const d = db.getSiblingDB(b);
      r[b] = d.getCollectionNames().filter(n => !n.startsWith("system.")).sort().map(n =>
        n + ":" + d.getCollection(n).countDocuments() + " docs/" + d.getCollection(n).getIndexes().length + " índices").join(", ");
      r[b] += " | suma importe Ventas=" + (d.Ventas.aggregate([{ $group: { _id: null, s: { $sum: "$importe" } } }]).toArray()[0] || {}).s; }
    print(r["'"$MBD"'"]); print(r["'"$MBD"'_restore"]);'
  SALIDA=$(docker exec "$MC" mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin --eval "$JS")
  ORIG=$(echo "$SALIDA" | sed -n 1p); REST=$(echo "$SALIDA" | sed -n 2p)
  echo "Origen   : $ORIG"; echo "Restaurada: $REST"
  if [ "$R" -eq 0 ] && [ "$ORIG" = "$REST" ]; then echo "RESULTADO: restauración MongoDB VÁLIDA"; else echo "RESULTADO: restauración MongoDB CON DIFERENCIAS"; FALLOS=$((FALLOS+1)); fi
fi
exit $FALLOS
