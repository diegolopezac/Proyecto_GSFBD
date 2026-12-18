-- =====================================================================
-- Laboratorio 4.6 · Métricas, verificación de integridad y alertas (PostgreSQL)
--   docker exec -it practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/lab4_6_metricas.sql
-- =====================================================================
\pset pager off

\echo '== 31.a Disponibilidad'
SELECT now() AS fecha_consulta, pg_postmaster_start_time() AS inicio_servicio,
       date_trunc('second', now() - pg_postmaster_start_time()) AS tiempo_activo,
       pg_is_in_recovery() AS es_replica;
\! pg_isready -U postgres -d bdventas

\echo '== 31.b Almacenamiento: tamaño de bases, tablas e índices'
SELECT datname AS base, pg_size_pretty(pg_database_size(datname)) AS tamano
FROM pg_database WHERE NOT datistemplate ORDER BY pg_database_size(datname) DESC;
SELECT relname AS tabla, pg_size_pretty(pg_relation_size(relid)) AS datos,
       pg_size_pretty(pg_indexes_size(relid)) AS indices, pg_size_pretty(pg_total_relation_size(relid)) AS total
FROM pg_stat_user_tables ORDER BY pg_total_relation_size(relid) DESC;
\! df -h /var/lib/postgresql/data | sed 's/^/   /'
SELECT pg_size_pretty(sum(size)) AS wal_en_disco, count(*) AS segmentos_wal FROM pg_ls_waldir();

\echo '== 31.c Conexiones'
SELECT coalesce(state, '(proceso de fondo)') AS estado, count(*) AS sesiones
FROM pg_stat_activity GROUP BY 1 ORDER BY 2 DESC;
SELECT count(*) AS conexiones_cliente, current_setting('max_connections')::int AS maximo,
       round(100.0 * count(*) / current_setting('max_connections')::int, 1) AS pct_uso
FROM pg_stat_activity WHERE backend_type = 'client backend';

\echo '== 31.d Operaciones, caché y errores (contadores acumulados)'
SELECT xact_commit, xact_rollback,
       round(100.0 * xact_rollback / NULLIF(xact_commit + xact_rollback, 0), 3) AS pct_rollback,
       blks_read AS bloques_desde_disco, blks_hit AS bloques_en_cache,
       round(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS cache_hit_pct,
       tup_returned, tup_fetched, tup_inserted, tup_updated, tup_deleted,
       deadlocks, temp_files, pg_size_pretty(temp_bytes) AS temp_bytes, stats_reset
FROM pg_stat_database WHERE datname = current_database();
SELECT wal_records, pg_size_pretty(wal_bytes) AS wal_generado, stats_reset FROM pg_stat_wal;

\echo '== 31.e Consultas activas (excepto esta sesión)'
SELECT pid, usename, state, date_trunc('milliseconds', now() - query_start) AS duracion,
       wait_event_type, wait_event, left(query, 60) AS consulta
FROM pg_stat_activity
WHERE state <> 'idle' AND backend_type = 'client backend' AND pid <> pg_backend_pid();

\echo '== 31.f Tablas: lecturas secuenciales vs por índice, tuplas muertas, mantenimiento'
SELECT relname, seq_scan, idx_scan, n_live_tup, n_dead_tup,
       last_vacuum, last_autovacuum, last_analyze, last_autoanalyze
FROM pg_stat_user_tables;
SELECT indexrelname AS indice, idx_scan AS usos, pg_size_pretty(pg_relation_size(indexrelid)) AS tamano
FROM pg_stat_user_indexes ORDER BY idx_scan DESC;

\echo '== 31.g Consultas con mayor tiempo acumulado (pg_stat_statements)'
SELECT calls AS llamadas, round(total_exec_time::numeric, 0) AS total_ms,
       round(mean_exec_time::numeric, 2) AS promedio_ms, rows AS filas,
       left(regexp_replace(query, '\s+', ' ', 'g'), 70) AS consulta
FROM pg_stat_statements WHERE dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
ORDER BY total_exec_time DESC LIMIT 5;

\echo '== 4.6.7 Verificación de integridad (en PostgreSQL no existe DBCC; se usa amcheck)'
CREATE EXTENSION IF NOT EXISTS amcheck;
-- bt_index_check lanza un ERROR si encuentra corrupción; si devuelve la fila, el índice está sano
SELECT c.relname AS indice, 'sin errores' AS resultado_bt_index_check
FROM pg_index i JOIN pg_class c ON c.oid = i.indexrelid, LATERAL bt_index_check(c.oid, true) AS chk
WHERE i.indrelid = 'ventas'::regclass;
SELECT count(*) AS problemas_en_tabla FROM verify_heapam('ventas');
\! pg_amcheck -U postgres -d bdventas --heapallindexed; echo "   pg_amcheck terminó con código de salida $?"
\echo '-- VACUUM VERBOSE: mantenimiento (no valida estructura; informa páginas y tuplas)'
VACUUM (VERBOSE, ANALYZE) ventas;

\echo '== 33. Evaluación de reglas de alerta (OK / ALERTA)'
WITH c AS (
  SELECT count(*) AS n, current_setting('max_connections')::int AS maximo
  FROM pg_stat_activity WHERE backend_type = 'client backend'),
d AS (
  SELECT round(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS hit, deadlocks
  FROM pg_stat_database WHERE datname = current_database()),
l AS (
  SELECT count(*) AS largas FROM pg_stat_activity
  WHERE state = 'active' AND now() - query_start > interval '30 seconds' AND backend_type = 'client backend'),
i AS (
  SELECT count(*) AS inactivas FROM pg_stat_activity
  WHERE state = 'idle in transaction' AND now() - state_change > interval '5 minutes')
SELECT 'A1 Conexiones >= 80% del máximo' AS regla, round(100.0 * c.n / c.maximo, 1) || ' %' AS valor,
       CASE WHEN 100.0 * c.n / c.maximo >= 80 THEN 'ALERTA (alta)' ELSE 'OK' END AS estado FROM c
UNION ALL
SELECT 'A2 Consultas activas > 30 s', l.largas::text, CASE WHEN l.largas > 0 THEN 'ALERTA (alta)' ELSE 'OK' END FROM l
UNION ALL
SELECT 'A4 Cache hit < 95 %', d.hit || ' %', CASE WHEN d.hit < 95 THEN 'ALERTA (media)' ELSE 'OK' END FROM d
UNION ALL
SELECT 'A5 Sesiones idle in transaction > 5 min', i.inactivas::text, CASE WHEN i.inactivas > 0 THEN 'ALERTA (media)' ELSE 'OK' END FROM i
UNION ALL
SELECT 'A6 Deadlocks acumulados', d.deadlocks::text, CASE WHEN d.deadlocks > 0 THEN 'REVISAR (informativa)' ELSE 'OK' END FROM d;
\echo '-- A3 Espacio libre en disco < 15 %:'
\! df -P /var/lib/postgresql/data | awk 'NR==2 {libre=int(100*$4/$2); printf "   libre=%d %%  ->  %s\n", libre, (libre < 15 ? "ALERTA (crítica)" : "OK")}'
