#!/usr/bin/env bash
# =====================================================================
# respaldo_mongodb.sh — Respaldo automatizado de BDventas (Laboratorio 4.7)
# Ejecuta mongodump (archivo único comprimido) dentro del contenedor, lo copia al
# equipo, lo verifica y registra fecha, duración, código de salida, tamaño y ubicación.
#
# Variables: MONGO_CONTENEDOR (practicaMongo)  MONGO_BD (BDventas)
#            DIR_RESPALDOS (./respaldos)  RETENCION_DIAS (7)
# Credenciales: MONGO_USUARIO y MONGO_CLAVE como variables de entorno (nunca en el
# script ni en el repositorio). La clave se entrega a mongodump en un archivo
# temporal con permisos 600 (--config) para que no aparezca en la lista de procesos.
# =====================================================================
set -uo pipefail
C=${MONGO_CONTENEDOR:-practicaMongo}; BD=${MONGO_BD:-BDventas}
DIR=${DIR_RESPALDOS:-$(cd "$(dirname "$0")" && pwd)/respaldos}; RET=${RETENCION_DIAS:-7}
: "${MONGO_USUARIO:?Defina MONGO_USUARIO}" "${MONGO_CLAVE:?Defina MONGO_CLAVE}"
mkdir -p "$DIR"
REGISTRO="$DIR/registro_respaldos.csv"; ALERTAS="$DIR/alertas.log"
[ -f "$REGISTRO" ] || echo "fecha_inicio,motor,base,archivo,tamano_bytes,duracion_s,codigo_salida,sha256,estado" > "$REGISTRO"

SELLO=$(date +%Y%m%d_%H%M%S); INICIO=$(date '+%Y-%m-%d %H:%M:%S'); T0=$(date +%s.%N)
ARCHIVO="${BD}_${SELLO}.archive.gz"; DESTINO="$DIR/$ARCHIVO"; TMP="/tmp/$ARCHIVO"
CONF="/tmp/.mongodump_$$.yaml"

printf 'password: "%s"\n' "$MONGO_CLAVE" | docker exec -i "$C" sh -c "umask 077; cat > $CONF"
docker exec "$C" mongodump --quiet --config="$CONF" -u "$MONGO_USUARIO" --authenticationDatabase admin \
  --db "$BD" --gzip --archive="$TMP"; CODIGO=$?
if [ $CODIGO -eq 0 ]; then docker cp "$C:$TMP" "$DESTINO" >/dev/null; CODIGO=$?; fi
# Verificación: mongorestore en modo simulación (--dryRun) debe poder leer el archivo completo
if [ $CODIGO -eq 0 ]; then
  docker exec "$C" mongorestore --quiet --config="$CONF" -u "$MONGO_USUARIO" --authenticationDatabase admin \
    --gzip --archive="$TMP" --dryRun > /dev/null 2>&1 || CODIGO=90
fi
docker exec "$C" rm -f "$TMP" "$CONF" 2>/dev/null
DURACION=$(printf "%.2f" "$(echo "$(date +%s.%N) - $T0" | bc)")
TAM=$( [ -f "$DESTINO" ] && stat -c %s "$DESTINO" || echo 0 )
HASH=$( [ -f "$DESTINO" ] && sha256sum "$DESTINO" | cut -c1-16 || echo "-" )
ESTADO=$( [ $CODIGO -eq 0 ] && echo OK || echo FALLO )
printf '%s,mongodb,%s,%s,%s,%s,%s,%s,%s\n' "$INICIO" "$BD" "$DESTINO" "$TAM" "$DURACION" "$CODIGO" "$HASH" "$ESTADO" >> "$REGISTRO"
if [ $CODIGO -eq 0 ]; then find "$DIR" -name "${BD}_*.archive.gz" -mtime +"$RET" -print -delete | sed 's/^/Eliminado por retención: /'; fi

echo "[$INICIO] MongoDB $BD -> $DESTINO  tamaño=${TAM} B  duración=${DURACION}s  código=$CODIGO  estado=$ESTADO"
if [ $CODIGO -ne 0 ]; then
  echo "[$INICIO] ALERTA crítica: falló el respaldo de MongoDB $BD (código $CODIGO)" | tee -a "$ALERTAS" >&2
  [ -n "${NOTIFICAR_CMD:-}" ] && $NOTIFICAR_CMD "Falló el respaldo de MongoDB $BD (código $CODIGO)"
fi
exit $CODIGO
