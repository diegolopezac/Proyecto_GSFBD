#!/usr/bin/env bash
# =====================================================================
# verificar_alertas.sh — Alertas de respaldo y espacio (Laboratorio 4.7, paso 40)
# Revisa el registro de respaldos y el disco, y genera ALERTA cuando:
#   R1 el último respaldo de un motor terminó con código distinto de 0      (crítica)
#   R2 el último respaldo exitoso tiene más de MAX_HORAS horas (26)          (alta)
#   R3 el respaldo nuevo pesa menos del 50 % del anterior (posible incompleto) (media)
#   R4 el espacio libre donde se guardan respaldos es menor a MIN_LIBRE_PCT % (15) (crítica)
# Las alertas se escriben en alertas.log y, si existe NOTIFICAR_CMD, se envían con ese
# comando (correo, Teams, etc.). Código de salida: número de alertas (0 = todo bien).
# Programación sugerida: cada hora con cron →  0 * * * * /ruta/verificar_alertas.sh
# =====================================================================
set -uo pipefail
DIR=${DIR_RESPALDOS:-$(cd "$(dirname "$0")" && pwd)/respaldos}
MAX_HORAS=${MAX_HORAS:-26}; MIN_LIBRE_PCT=${MIN_LIBRE_PCT:-15}
REGISTRO="$DIR/registro_respaldos.csv"; ALERTAS="$DIR/alertas.log"
AHORA=$(date '+%Y-%m-%d %H:%M:%S'); N=0
alerta() { N=$((N+1)); echo "[$AHORA] ALERTA $1" | tee -a "$ALERTAS"; [ -n "${NOTIFICAR_CMD:-}" ] && $NOTIFICAR_CMD "$1"; }
ok() { echo "[$AHORA] OK     $1"; }

[ -f "$REGISTRO" ] || { alerta "(crítica) no existe el registro de respaldos $REGISTRO"; exit $N; }
for MOTOR in postgresql mongodb; do
  ULT=$(grep ",$MOTOR," "$REGISTRO" | tail -1)
  if [ -z "$ULT" ]; then alerta "(crítica) R1 $MOTOR: no hay respaldos registrados"; continue; fi
  COD=$(echo "$ULT" | cut -d, -f7)
  if [ "$COD" != "0" ]; then alerta "(crítica) R1 $MOTOR: el último respaldo falló con código $COD"; else ok "R1 $MOTOR: último respaldo con código 0"; fi
  EXITO=$(grep ",$MOTOR," "$REGISTRO" | awk -F, '$7 == 0' | tail -1)
  if [ -n "$EXITO" ]; then
    HORAS=$(( ( $(date +%s) - $(date -d "$(echo "$EXITO" | cut -d, -f1)" +%s) ) / 3600 ))
    if [ "$HORAS" -gt "$MAX_HORAS" ]; then alerta "(alta) R2 $MOTOR: último respaldo exitoso hace $HORAS h (> $MAX_HORAS h)"; else ok "R2 $MOTOR: último respaldo exitoso hace $HORAS h"; fi
    TAMS=$(grep ",$MOTOR," "$REGISTRO" | awk -F, '$7 == 0 {print $5}' | tail -2)
    if [ "$(echo "$TAMS" | wc -l)" -eq 2 ]; then
      ANT=$(echo "$TAMS" | head -1); NUE=$(echo "$TAMS" | tail -1)
      if [ "$NUE" -lt $((ANT / 2)) ]; then alerta "(media) R3 $MOTOR: el respaldo bajó de $ANT a $NUE bytes"; else ok "R3 $MOTOR: tamaño estable ($ANT -> $NUE bytes)"; fi
    fi
  else alerta "(alta) R2 $MOTOR: no hay ningún respaldo exitoso"; fi
done
LIBRE=$(df -P "$DIR" | awk 'NR==2 {print int(100 * $4 / $2)}')   # disponible / tamaño total
if [ "$LIBRE" -lt "$MIN_LIBRE_PCT" ]; then alerta "(crítica) R4 espacio libre en $DIR: ${LIBRE}% (< ${MIN_LIBRE_PCT}%)"; else ok "R4 espacio libre en $DIR: ${LIBRE}%"; fi
exit $N
