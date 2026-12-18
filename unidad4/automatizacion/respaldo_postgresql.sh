#!/usr/bin/env bash
# =====================================================================
# respaldo_postgresql.sh — Respaldo automatizado de bdventas (Laboratorio 4.7)
# Ejecuta pg_dump dentro del contenedor, copia el archivo al equipo, lo verifica,
# aplica retención y registra fecha, duración, código de salida, tamaño y ubicación.
#
# Configuración por variables de entorno (valores por defecto entre paréntesis):
#   PG_CONTENEDOR (practicaPostgres)  PG_BD (bdventas)  PG_USUARIO (postgres)
#   DIR_RESPALDOS (./respaldos)       RETENCION_DIAS (7)
# Dentro del contenedor la conexión local de "postgres" no pide contraseña, así que
# este script no maneja ninguna credencial.
# Programación sugerida (cron, todos los días a las 02:00):
#   0 2 * * * /ruta/automatizacion/respaldo_postgresql.sh >> /ruta/respaldos/cron.log 2>&1
# =====================================================================
set -uo pipefail
C=${PG_CONTENEDOR:-practicaPostgres}; BD=${PG_BD:-bdventas}; U=${PG_USUARIO:-postgres}
DIR=${DIR_RESPALDOS:-$(cd "$(dirname "$0")" && pwd)/respaldos}; RET=${RETENCION_DIAS:-7}
mkdir -p "$DIR"
REGISTRO="$DIR/registro_respaldos.csv"; ALERTAS="$DIR/alertas.log"
[ -f "$REGISTRO" ] || echo "fecha_inicio,motor,base,archivo,tamano_bytes,duracion_s,codigo_salida,sha256,estado" > "$REGISTRO"

SELLO=$(date +%Y%m%d_%H%M%S); INICIO=$(date '+%Y-%m-%d %H:%M:%S'); T0=$(date +%s.%N)
ARCHIVO="${BD}_${SELLO}.dump"; DESTINO="$DIR/$ARCHIVO"
TMP="/tmp/$ARCHIVO"

# 1) Respaldo en formato personalizado (-Fc: comprimido y apto para pg_restore selectivo)
docker exec "$C" pg_dump -U "$U" -Fc -d "$BD" -f "$TMP"; CODIGO=$?
# 2) Copia al equipo anfitrión y limpieza del temporal dentro del contenedor
if [ $CODIGO -eq 0 ]; then docker cp "$C:$TMP" "$DESTINO" >/dev/null; CODIGO=$?; fi
docker exec "$C" rm -f "$TMP" 2>/dev/null
# 3) Verificación: el archivo existe, no está vacío y pg_restore puede leer su índice (TOC)
if [ $CODIGO -eq 0 ]; then
  if [ ! -s "$DESTINO" ] || ! docker exec -i "$C" pg_restore --list < "$DESTINO" > /dev/null 2>&1; then CODIGO=90; fi
fi
DURACION=$(printf "%.2f" "$(echo "$(date +%s.%N) - $T0" | bc)")
TAM=$( [ -f "$DESTINO" ] && stat -c %s "$DESTINO" || echo 0 )
HASH=$( [ -f "$DESTINO" ] && sha256sum "$DESTINO" | cut -c1-16 || echo "-" )
ESTADO=$( [ $CODIGO -eq 0 ] && echo OK || echo FALLO )
printf '%s,postgresql,%s,%s,%s,%s,%s,%s,%s\n' "$INICIO" "$BD" "$DESTINO" "$TAM" "$DURACION" "$CODIGO" "$HASH" "$ESTADO" >> "$REGISTRO"

# 4) Retención: elimina respaldos con más de RET días (solo si este respaldo fue exitoso)
if [ $CODIGO -eq 0 ]; then find "$DIR" -name "${BD}_*.dump" -mtime +"$RET" -print -delete | sed 's/^/Eliminado por retención: /'; fi

echo "[$INICIO] PostgreSQL $BD -> $DESTINO  tamaño=${TAM} B  duración=${DURACION}s  código=$CODIGO  estado=$ESTADO"
if [ $CODIGO -ne 0 ]; then
  echo "[$INICIO] ALERTA crítica: falló el respaldo de PostgreSQL $BD (código $CODIGO)" | tee -a "$ALERTAS" >&2
  [ -n "${NOTIFICAR_CMD:-}" ] && $NOTIFICAR_CMD "Falló el respaldo de PostgreSQL $BD (código $CODIGO)"
fi
exit $CODIGO
