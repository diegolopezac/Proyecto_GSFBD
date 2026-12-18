-- =====================================================================
-- Laboratorio 4.1 · Diagnóstico inicial (PostgreSQL)
-- Ejecución:
--   docker cp ./postgresql/. practicaPostgres:/tmp/lab/
--   docker exec -it practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/lab4_1_diagnostico.sql
-- =====================================================================
\pset pager off
\timing on

\echo '== 0. Motor, versión y configuración relevante'
SELECT version();
SELECT name, setting, unit
FROM pg_settings
WHERE name IN ('shared_buffers','effective_cache_size','work_mem','maintenance_work_mem',
               'max_connections','random_page_cost','default_statistics_target',
               'autovacuum','max_parallel_workers_per_gather','deadlock_timeout')
ORDER BY name;

\echo '== 1. Índices existentes (línea base: solo la clave primaria)'
SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'ventas';

\echo '== 2. Consulta por cliente: plan y estadísticas reales (guía 4.1.1)'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas WHERE idcliente = 101;

SELECT COUNT(*) AS filas_devueltas_cliente_101 FROM ventas WHERE idcliente = 101;

\echo '== 3. Tiempo de respuesta repetido: 300 ejecuciones, 1 cliente (promedio y percentiles)'
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 1 300

\echo '== 4. Throughput (guía 4.1.2): dos muestras de pg_stat_database separadas por una carga conocida'
SELECT xact_commit AS commits_1, extract(epoch FROM clock_timestamp()) AS t_1
FROM pg_stat_database WHERE datname = current_database() \gset
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 4 1000
SELECT pg_stat_clear_snapshot();
SELECT xact_commit - :commits_1 AS transacciones_en_intervalo,
       round((extract(epoch FROM clock_timestamp()) - :t_1)::numeric, 2) AS segundos,
       round((xact_commit - :commits_1) / (extract(epoch FROM clock_timestamp()) - :t_1)::numeric, 1) AS transacciones_por_segundo
FROM pg_stat_database WHERE datname = current_database();

SELECT datname, numbackends, xact_commit, xact_rollback, blks_read, blks_hit,
       round(100.0 * blks_hit / NULLIF(blks_hit + blks_read, 0), 2) AS cache_hit_pct,
       tup_returned, tup_fetched, tup_inserted, tup_updated, tup_deleted, deadlocks
FROM pg_stat_database WHERE datname = current_database();

\echo '== 5. Sesiones activas y esperas (guía 4.1.3)'
SELECT pid, usename, application_name, state, wait_event_type, wait_event, left(query, 60) AS query
FROM pg_stat_activity WHERE datname = current_database();

SELECT count(*) AS conexiones_totales,
       current_setting('max_connections')::int AS max_connections,
       round(100.0 * count(*) / current_setting('max_connections')::int, 1) AS pct_uso
FROM pg_stat_activity WHERE backend_type = 'client backend';

\echo '== 6. Tamaño de la base, de la tabla y de sus índices'
SELECT pg_size_pretty(pg_database_size(current_database())) AS tamano_bd;
SELECT pg_size_pretty(pg_relation_size('ventas'))       AS datos_tabla,
       pg_size_pretty(pg_indexes_size('ventas'))        AS indices,
       pg_size_pretty(pg_total_relation_size('ventas')) AS total_tabla;

\echo '== 7. Lecturas secuenciales vs por índice en la tabla'
SELECT relname, seq_scan, seq_tup_read, idx_scan, n_live_tup, n_dead_tup, last_autoanalyze
FROM pg_stat_user_tables WHERE relname = 'ventas';
