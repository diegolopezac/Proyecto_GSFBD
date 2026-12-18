#!/usr/bin/env bash
# =====================================================================
# lab4_6_incidente_demo.sh — Laboratorio 4.6 (PostgreSQL): carga controlada,
# diagnóstico de un incidente de desempeño, mitigación y validación.
# Requiere haber ejecutado lab4_6_0_habilitar_monitoreo.sql (pg_stat_statements).
# Uso:  bash lab4_6_incidente_demo.sh  [CLIENTES=16 SEG=20 por variables de entorno]
# Genera además ../evidencias/pg_carga_progreso.csv (tps y latencia cada 2 s).
# =====================================================================
set -u
C=${PG_CONTENEDOR:-practicaPostgres}
CLIENTES=${CLIENTES:-16}; SEG=${SEG:-20}
CSV=${CSV:-$(dirname "$0")/../evidencias/pg_carga_progreso.csv}
psqlc() { docker exec -i "$C" psql -U postgres -d bdventas -X "$@"; }

carga() {  # carga <archivo.pgbench> <fase>: pgbench con progreso cada 2 s y percentiles
  local salida
  salida=$(docker exec "$C" bash -c "cd \$(mktemp -d) && pgbench -U postgres -n -c $CLIENTES -j 4 -T $SEG -P 2 -l --log-prefix=lat -f /tmp/lab/$1 bdventas 2>&1 | grep -E '^progress|^tps|^latency average|^number of transactions actually'; cat lat.* | awk '{print \$3/1000.0}' | sort -g | awk '{a[NR]=\$1} END {printf \"percentiles: p50=%.1f ms  p95=%.1f ms  p99=%.1f ms  (n=%d)\\n\", a[int(NR*0.50)], a[int(NR*0.95)], a[int(NR*0.99)], NR}'")
  echo "$salida"
  echo "$salida" | awk -v f="$2" '/^progress/ {gsub(",",""); print f "," $2 "," $4 "," $7}' >> "$CSV"
}
monitor() {  # instantánea durante la carga
  sleep 8
  echo "[Monitor t=8 s] Sesiones activas por consulta (pg_stat_activity):"
  psqlc <<'SQL'
SELECT count(*) AS sesiones, max(date_trunc('milliseconds', now() - query_start)) AS duracion_max,
       string_agg(DISTINCT coalesce(wait_event_type, 'CPU (sin espera)'), ', ') AS esperas,
       left(regexp_replace(query, '\s+', ' ', 'g'), 70) AS consulta
FROM pg_stat_activity
WHERE datname = 'bdventas' AND state = 'active' AND pid <> pg_backend_pid()
GROUP BY 4 ORDER BY 1 DESC;
SELECT count(*) FILTER (WHERE state = 'active') AS activas, count(*) AS total,
       current_setting('max_connections') AS max_conexiones
FROM pg_stat_activity WHERE backend_type = 'client backend';
SQL
  echo "[Monitor t=8 s] Uso de CPU y memoria del contenedor (docker stats):"
  docker stats --no-stream --format "{{.Name}}  CPU={{.CPUPerc}}  MEM={{.MemUsage}}" "$C" | tr -d '\000' | sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g' 
}

echo "fase,segundo,tps,latencia_ms" > "$CSV"
echo "== Fase 0: línea base — se reinician las estadísticas por consulta"
psqlc -qc "SELECT pg_stat_statements_reset();" >/dev/null
psqlc -qc "DROP INDEX IF EXISTS idx_ventas_fecha;"   # por si quedó de una ejecución anterior
psqlc -c "SELECT indexname FROM pg_indexes WHERE tablename = 'ventas' ORDER BY 1;"
INICIO=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo
echo "== Fase 1: INCIDENTE simulado — $CLIENTES usuarios ejecutan el reporte mensual durante $SEG s"
monitor & carga consulta_reporte_lento.pgbench incidente; wait

echo
echo "== Fase 2: DIAGNÓSTICO"
echo "-- Consultas más costosas (pg_stat_statements):"
psqlc <<'SQL'
SELECT calls AS llamadas, round(total_exec_time::numeric, 0) AS tiempo_total_ms,
       round(mean_exec_time::numeric, 2) AS promedio_ms, round(max_exec_time::numeric, 2) AS max_ms,
       shared_blks_hit + shared_blks_read AS bloques_leidos,
       left(regexp_replace(query, '\s+', ' ', 'g'), 90) AS consulta
FROM pg_stat_statements WHERE dbid = (SELECT oid FROM pg_database WHERE datname = 'bdventas')
ORDER BY total_exec_time DESC LIMIT 3;
SQL
echo "-- Plan de ejecución de la consulta sospechosa:"
psqlc <<'SQL'
EXPLAIN (ANALYZE, BUFFERS)
SELECT ciudad, count(*) AS ventas, sum(importe) AS total FROM ventas
WHERE to_char(fecha_venta, 'YYYY-MM') = '2026-01' GROUP BY ciudad ORDER BY ciudad;
SQL
echo "-- Consultas registradas como lentas (> log_min_duration_statement) en el log del servidor:"
echo "   total: $(docker logs --since "$INICIO" "$C" 2>&1 | grep -c 'duration:')"
docker logs --since "$INICIO" "$C" 2>&1 | grep 'duration:' | head -2

echo
echo "== Fase 3: MITIGACIÓN — índice sin bloquear escrituras + consulta reescrita por rango"
psqlc -c "CREATE INDEX CONCURRENTLY IF NOT EXISTS idx_ventas_fecha ON ventas (fecha_venta);" -c "ANALYZE ventas;"
psqlc <<'SQL'
EXPLAIN (ANALYZE, BUFFERS)
SELECT ciudad, count(*) AS ventas, sum(importe) AS total FROM ventas
WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01'
GROUP BY ciudad ORDER BY ciudad;
SQL
psqlc -qc "SELECT pg_stat_statements_reset();" >/dev/null
INICIO2=$(date -u +%Y-%m-%dT%H:%M:%SZ)

echo
echo "== Fase 4: VALIDACIÓN — misma carga ($CLIENTES usuarios, $SEG s) con la consulta optimizada"
monitor & carga consulta_reporte_optimizado.pgbench mitigado; wait
psqlc <<'SQL'
SELECT calls AS llamadas, round(total_exec_time::numeric, 0) AS tiempo_total_ms,
       round(mean_exec_time::numeric, 2) AS promedio_ms, round(max_exec_time::numeric, 2) AS max_ms,
       left(regexp_replace(query, '\s+', ' ', 'g'), 90) AS consulta
FROM pg_stat_statements WHERE dbid = (SELECT oid FROM pg_database WHERE datname = 'bdventas')
ORDER BY total_exec_time DESC LIMIT 1;
SQL
echo "-- Consultas lentas registradas tras la mitigación: $(docker logs --since "$INICIO2" "$C" 2>&1 | grep -c 'duration:')"
