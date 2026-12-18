-- =====================================================================
-- Laboratorio 4.3 · Diseño y evaluación de índices (PostgreSQL)
--   docker exec -it practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/lab4_3_indices.sql
-- =====================================================================
\pset pager off
\timing on

\echo '== 0. Función de apoyo: inserta lotes de prueba, mide tiempo y WAL, y los REVIERTE'
CREATE OR REPLACE FUNCTION prueba_insercion(n int, repeticiones int)
RETURNS TABLE (repeticion int, ms numeric, wal_kb numeric)
LANGUAGE plpgsql AS $$
DECLARE
  t0 timestamptz; lsn0 pg_lsn; d numeric; w numeric;
BEGIN
  FOR i IN 1..repeticiones LOOP
    BEGIN
      lsn0 := pg_current_wal_insert_lsn();
      t0   := clock_timestamp();
      INSERT INTO ventas (idcliente, fecha_venta, importe, estado, ciudad)
      SELECT floor(random() * 2000 + 1)::INT,
             DATE '2025-01-01' + floor(random() * 699)::INT,
             round((random() * 14950 + 50)::NUMERIC, 2),
             (ARRAY['Pagada', 'Pendiente'])[floor(random() * 2 + 1)::INT],
             (ARRAY['Culiacan', 'Los Mochis', 'Guasave', 'Guamuchil', 'Mazatlan'])[floor(random() * 5 + 1)::INT]
      FROM generate_series(1, n);
      d := round((extract(epoch FROM clock_timestamp() - t0) * 1000)::numeric, 2);
      w := round((pg_wal_lsn_diff(pg_current_wal_insert_lsn(), lsn0) / 1024.0)::numeric, 1);
      RAISE EXCEPTION USING ERRCODE = 'P0001', MESSAGE = d || ';' || w;  -- revierte el lote
    EXCEPTION WHEN SQLSTATE 'P0001' THEN
      repeticion := i;
      ms     := split_part(SQLERRM, ';', 1)::numeric;
      wal_kb := split_part(SQLERRM, ';', 2)::numeric;
      RETURN NEXT;
    END;
  END LOOP;
  -- la secuencia no es transaccional: se reajusta para no dejar huecos en id
  PERFORM setval('ventas_id_seq', (SELECT max(id) FROM ventas));
END $$;

\echo '== 1. ANTES: búsqueda por cliente y por estado + fecha SIN índices específicos'
SELECT indexname FROM pg_indexes WHERE tablename = 'ventas';
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas WHERE idcliente = 101;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas
WHERE estado = 'Pendiente' AND fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 1 300
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_estado_fecha.pgbench 1 300

\echo '-- Inserción de prueba ANTES de agregar índices (5 lotes de 10,000 filas, revertidos)'
SELECT 'PK solamente (1 índice)' AS configuracion,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric, 2) AS mediana_ms,
       round(avg(wal_kb)) AS wal_kb_promedio
FROM prueba_insercion(10000, 5);

\echo '== 2. Se crean un índice simple y uno compuesto (guía 4.3.1 y 4.3.2)'
CREATE INDEX idx_ventas_cliente      ON ventas (idcliente);
CREATE INDEX idx_ventas_estado_fecha ON ventas (estado, fecha_venta);
ANALYZE ventas;

\echo '== 3. DESPUÉS: mismas consultas'
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas WHERE idcliente = 101;
EXPLAIN (ANALYZE, BUFFERS)
SELECT * FROM ventas
WHERE estado = 'Pendiente' AND fecha_venta >= DATE '2026-01-01' AND fecha_venta < DATE '2026-02-01';
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 1 300
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_estado_fecha.pgbench 1 300

\echo '== 4. Costo de escritura: inserciones con 3 índices y con 5 índices'
SELECT 'PK + cliente + estado_fecha (3 índices)' AS configuracion,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric, 2) AS mediana_ms,
       round(avg(wal_kb)) AS wal_kb_promedio
FROM prueba_insercion(10000, 5);

CREATE INDEX idx_ventas_ciudad  ON ventas (ciudad);
CREATE INDEX idx_ventas_importe ON ventas (importe);
SELECT 'PK + 4 secundarios (5 índices)' AS configuracion,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY ms)::numeric, 2) AS mediana_ms,
       round(avg(wal_kb)) AS wal_kb_promedio
FROM prueba_insercion(10000, 5);

\echo '-- Efecto colateral: los lotes revertidos dejan tuplas muertas (MVCC) y la tabla crece'
SELECT n_live_tup, n_dead_tup, pg_size_pretty(pg_relation_size('ventas')) AS datos
FROM pg_stat_user_tables WHERE relname = 'ventas';
VACUUM (ANALYZE) ventas;   -- recupera el espacio (y trunca las páginas vacías del final)
SELECT n_live_tup, n_dead_tup, pg_size_pretty(pg_relation_size('ventas')) AS datos
FROM pg_stat_user_tables WHERE relname = 'ventas';

\echo '-- Espacio ocupado por cada índice'
SELECT indexrelname AS indice, pg_size_pretty(pg_relation_size(indexrelid)) AS tamano
FROM pg_stat_user_indexes WHERE relname = 'ventas' ORDER BY indexrelname;
SELECT pg_size_pretty(pg_relation_size('ventas')) AS datos, pg_size_pretty(pg_indexes_size('ventas')) AS indices;

\echo '== 5. Cuándo NO crear índices: estado tiene 2 valores (~50% cada uno)'
CREATE INDEX idx_ventas_estado ON ventas (estado);
ANALYZE ventas;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas WHERE estado = 'Pagada';
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas WHERE ciudad = 'Culiacan';
\echo '-- Comparación: mismo filtro forzando lectura secuencial (solo diagnóstico)'
SET enable_bitmapscan = off;
SET enable_indexscan = off;
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM ventas WHERE estado = 'Pagada';
RESET enable_bitmapscan;
RESET enable_indexscan;
\echo '-- Tiempo de respuesta real (incluye enviar ~25,000 filas al cliente): con índice vs sin índice'
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_estado.pgbench 1 100
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_estado_seq.pgbench 1 100
\echo '-- Uso real de cada índice (idx_scan) tras la carga de prueba'
SELECT indexrelname AS indice, idx_scan AS veces_usado
FROM pg_stat_user_indexes WHERE relname = 'ventas' ORDER BY indexrelname;

\echo '== 6. Conjunto mínimo propuesto: PK + idx_ventas_cliente + idx_ventas_estado_fecha'
DROP INDEX idx_ventas_estado;    -- poco selectivo y redundante con el prefijo de (estado, fecha_venta)
DROP INDEX idx_ventas_ciudad;    -- 5 valores, ~20% por ciudad: el plan sigue siendo Seq Scan
DROP INDEX idx_ventas_importe;   -- sin consultas frecuentes por importe en la carga actual
DROP FUNCTION prueba_insercion(int, int);
\echo '-- Sin idx_ventas_estado, un conteo por estado se resuelve con el prefijo del índice compuesto'
EXPLAIN (ANALYZE, BUFFERS) SELECT count(*) FROM ventas WHERE estado = 'Pagada';
SELECT indexname, indexdef FROM pg_indexes WHERE tablename = 'ventas';
SELECT count(*) AS total_ventas, max(id) AS max_id, (SELECT last_value FROM ventas_id_seq) AS secuencia FROM ventas;
