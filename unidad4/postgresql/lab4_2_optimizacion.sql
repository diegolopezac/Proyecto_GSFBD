-- =====================================================================
-- Laboratorio 4.2 · Optimización comparativa (PostgreSQL)
--   docker exec -it practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/lab4_2_optimizacion.sql
-- Consulta de estudio: "ventas de enero de 2026".
-- NOTA: en la tabla del profesor fecha_venta es DATE (en la guía es TIMESTAMP).
-- =====================================================================
\pset pager off
\timing on

\echo '== 1. Volumen de datos (se requieren al menos 10,000 ventas)'
SELECT count(*) AS total_ventas FROM ventas;

\echo '== 2. ANTES: búsqueda sin índice, con funciones aplicadas a la columna'
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas
WHERE EXTRACT(YEAR FROM fecha_venta) = 2026 AND EXTRACT(MONTH FROM fecha_venta) = 1;

\echo '== 3. Reescritura: rango semiabierto [2026-01-01, 2026-02-01) y proyección limitada'
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, idcliente, importe FROM ventas
WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';

\echo '-- La reescritura conserva la semántica (mismo conjunto de filas):'
SELECT (SELECT count(*) FROM ventas
         WHERE EXTRACT(YEAR FROM fecha_venta) = 2026 AND EXTRACT(MONTH FROM fecha_venta) = 1) AS filas_con_funcion,
       (SELECT count(*) FROM ventas
         WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01')       AS filas_con_rango,
       (SELECT count(*) FROM (
          SELECT id FROM ventas WHERE EXTRACT(YEAR FROM fecha_venta) = 2026 AND EXTRACT(MONTH FROM fecha_venta) = 1
          EXCEPT
          SELECT id FROM ventas WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01') d) AS filas_distintas;

\echo '-- Tiempo de respuesta SIN índice (300 ejecuciones, mes aleatorio de 2026)'
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_mes_funcion.pgbench 1 300
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_mes_rango.pgbench 1 300

\echo '== 4. ¿Qué forma de la consulta puede usar un índice en fecha_venta? (índice temporal)'
CREATE INDEX idx_ventas_fecha_tmp ON ventas (fecha_venta);
ANALYZE ventas;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas
WHERE EXTRACT(YEAR FROM fecha_venta) = 2026 AND EXTRACT(MONTH FROM fecha_venta) = 1;
EXPLAIN (ANALYZE, BUFFERS)
SELECT id, idcliente, importe FROM ventas
WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';
\echo '-- Tiempo de respuesta CON índice en fecha_venta'
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_mes_funcion.pgbench 1 300
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_mes_rango.pgbench 1 300

\echo '-- Observación: como fecha_venta es DATE, DATE(fecha_venta) es una conversión nula y'
\echo '-- PostgreSQL la elimina; el ejemplo de la guía solo aplica con columnas TIMESTAMP.'
EXPLAIN SELECT * FROM ventas WHERE DATE(fecha_venta) = DATE '2026-01-10';

\echo '== 5. Proyección limitada + índice que cubre la consulta (Index Only Scan)'
CREATE INDEX idx_ventas_fecha_cubre_tmp ON ventas (fecha_venta) INCLUDE (idcliente, importe);
VACUUM (ANALYZE) ventas;   -- actualiza el mapa de visibilidad, necesario para Index Only Scan
EXPLAIN (ANALYZE, BUFFERS)
SELECT idcliente, importe FROM ventas
WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas
WHERE fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';

\echo '== 6. Estadísticas del optimizador (guía 4.2.3)'
ANALYZE ventas;
SELECT relname, n_live_tup, last_analyze, last_autoanalyze
FROM pg_stat_user_tables WHERE relname = 'ventas';
SELECT attname, n_distinct, most_common_vals, most_common_freqs
FROM pg_stats WHERE tablename = 'ventas' AND attname IN ('estado', 'ciudad', 'idcliente');

\echo '-- Experimento: copia de la tabla SIN estadísticas (autovacuum desactivado solo en la copia)'
DROP TABLE IF EXISTS ventas_sin_estadisticas;
CREATE TABLE ventas_sin_estadisticas WITH (autovacuum_enabled = false) AS SELECT * FROM ventas;
CREATE INDEX idx_vse_estado ON ventas_sin_estadisticas (estado);
SELECT relname, n_live_tup, last_analyze, last_autoanalyze
FROM pg_stat_user_tables WHERE relname = 'ventas_sin_estadisticas';
\echo '-- Sin estadísticas: estimación de filas para estado = Pagada'
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas_sin_estadisticas WHERE estado = 'Pagada';
ANALYZE ventas_sin_estadisticas;
\echo '-- Con estadísticas actualizadas (ANALYZE):'
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas_sin_estadisticas WHERE estado = 'Pagada';
SELECT relname, n_live_tup, last_analyze FROM pg_stat_user_tables WHERE relname = 'ventas_sin_estadisticas';

\echo '== 7. Limpieza: se eliminan los objetos temporales del laboratorio'
DROP TABLE ventas_sin_estadisticas;
DROP INDEX idx_ventas_fecha_tmp;
DROP INDEX idx_ventas_fecha_cubre_tmp;
SELECT indexname FROM pg_indexes WHERE tablename = 'ventas';
