#!/usr/bin/env bash
# =====================================================================
# lab4_5_concurrencia_demo.sh — Laboratorio 4.5 (PostgreSQL), versión automática.
# Lanza sesiones psql simultáneas contra el contenedor y registra:
#   1) bloqueo por la misma fila (COMMIT y ROLLBACK)   2) deadlock
#   3) lectura no repetible (READ COMMITTED) vs REPEATABLE READ
#   4) mitigación con lock_timeout
# Al final restaura los importes originales de las filas usadas.
# Uso (Linux, macOS, WSL o Git Bash con Docker):  bash lab4_5_concurrencia_demo.sh
# =====================================================================
set -u
C=${PG_CONTENEDOR:-practicaPostgres}
DIR=$(mktemp -d)
psqlc() { docker exec -i "$C" psql -U postgres -d bdventas -X -v ON_ERROR_STOP=0 "$@"; }
sesion() {  # sesion <nombre> <archivo_salida>  (lee SQL por stdin)
  psqlc 2>&1 | sed "s/^/[$1] /" > "$2"
}

echo "== Valores originales (se restauran al final)"
psqlc -c "SELECT id, importe FROM ventas WHERE id IN (1,2,3) ORDER BY id;"
ORIG=$(psqlc -At -c "SELECT string_agg(format('UPDATE ventas SET importe = %s WHERE id = %s;', importe, id), ' ') FROM ventas WHERE id IN (1,2,3);")
DL0=$(psqlc -At -c "SELECT deadlocks FROM pg_stat_database WHERE datname = 'bdventas';")

for FIN in COMMIT ROLLBACK; do
  echo
  echo "== Escenario 1 ($FIN): la sesión A modifica la fila 1 y la sesión B intenta modificarla"
  psqlc -At -c "SELECT 'importe inicial fila 1 = ' || importe FROM ventas WHERE id = 1;"
  sesion "Sesión A" "$DIR/a.txt" <<SQL &
\timing on
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'A: fila 1 bloqueada, espera 5 s antes de $FIN' AS evento;
SELECT pg_sleep(5);
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'A: ejecuta $FIN' AS evento;
$FIN;
SQL
  sleep 1
  sesion "Sesión B" "$DIR/b.txt" <<'SQL' &
\timing on
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'B: intenta UPDATE de la fila 1' AS evento;
UPDATE ventas SET importe = importe + 5 WHERE id = 1;
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'B: UPDATE terminado' AS evento;
SQL
  sleep 2
  echo "[Monitor] Sesiones en espera de bloqueo (pg_stat_activity) y bloqueos (pg_locks):"
  psqlc <<'SQL'
SELECT pid, state, wait_event_type, wait_event, pg_blocking_pids(pid) AS bloqueado_por,
       date_trunc('second', now() - query_start) AS esperando, left(query, 55) AS query
FROM pg_stat_activity WHERE wait_event_type = 'Lock';
SELECT l.pid, l.locktype, l.mode, l.granted, l.transactionid
FROM pg_locks l JOIN pg_stat_activity a USING (pid)
WHERE a.datname = 'bdventas' AND l.locktype IN ('transactionid', 'tuple')
ORDER BY l.pid, l.granted DESC;
SQL
  wait
  cat "$DIR/a.txt" "$DIR/b.txt" | grep -vE '^\[.*\] *$'
  psqlc -At -c "SELECT 'importe final fila 1 = ' || importe FROM ventas WHERE id = 1;"
  psqlc -q -c "$ORIG"
done

echo
echo "== Escenario 2: DEADLOCK — A bloquea fila 1 y luego pide la 2; B bloquea la 2 y luego pide la 1"
sesion "Sesión A" "$DIR/a.txt" <<'SQL' &
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
SELECT pg_sleep(2);
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'A: pide la fila 2' AS evento;
UPDATE ventas SET importe = importe + 1 WHERE id = 2;
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'A: terminó' AS evento;
ROLLBACK;
SQL
sleep 0.5
sesion "Sesión B" "$DIR/b.txt" <<'SQL' &
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 2;
SELECT pg_sleep(2);
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'B: pide la fila 1' AS evento;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
SELECT to_char(clock_timestamp(), 'HH24:MI:SS.MS') AS hora, 'B: terminó' AS evento;
ROLLBACK;
SQL
wait
cat "$DIR/a.txt" "$DIR/b.txt" | grep -vE '^\[.*\] *$'
DL1=$(psqlc -At -c "SELECT deadlocks FROM pg_stat_database WHERE datname = 'bdventas';")
echo "Contador pg_stat_database.deadlocks: antes=$DL0 después=$DL1"
echo "Registro del servidor (docker logs):"
docker logs --since 30s "$C" 2>&1 | grep -A4 "deadlock detected" | head -12

echo
echo "== Escenario 3: lectura NO repetible en READ COMMITTED vs REPEATABLE READ"
for NIVEL in "READ COMMITTED" "REPEATABLE READ"; do
  echo "-- Nivel: $NIVEL"
  sesion "Sesión A" "$DIR/a.txt" <<SQL &
BEGIN ISOLATION LEVEL $NIVEL;
SELECT 'A: 1.ª lectura' AS evento, importe FROM ventas WHERE id = 3;
SELECT pg_sleep(3);
SELECT 'A: 2.ª lectura (B ya confirmó +100)' AS evento, importe FROM ventas WHERE id = 3;
UPDATE ventas SET importe = importe + 1 WHERE id = 3;
COMMIT;
SQL
  sleep 1
  sesion "Sesión B" "$DIR/b.txt" <<'SQL' &
UPDATE ventas SET importe = importe + 100 WHERE id = 3;
SELECT 'B: +100 confirmado (autocommit)' AS evento;
SQL
  wait
  cat "$DIR/a.txt" "$DIR/b.txt" | grep -vE '^\[.*\] *$'
  psqlc -At -c "SELECT 'importe final fila 3 = ' || importe FROM ventas WHERE id = 3;"
  psqlc -q -c "$ORIG"
done

echo
echo "== Escenario 4: mitigación con lock_timeout (B no espera más de 2 s)"
sesion "Sesión A" "$DIR/a.txt" <<'SQL' &
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
SELECT pg_sleep(4);
ROLLBACK;
SQL
sleep 1
sesion "Sesión B" "$DIR/b.txt" <<'SQL'
\timing on
SET lock_timeout = '2s';
UPDATE ventas SET importe = importe + 5 WHERE id = 1;
SQL
wait
cat "$DIR/b.txt" | grep -vE '^\[.*\] *$'

echo
echo "== Restauración de valores originales"
psqlc -q -c "$ORIG"
psqlc -c "SELECT id, importe FROM ventas WHERE id IN (1,2,3) ORDER BY id;"
rm -rf "$DIR"
