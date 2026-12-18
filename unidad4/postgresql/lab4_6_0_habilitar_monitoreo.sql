-- =====================================================================
-- Laboratorio 4.6 · Paso previo: habilitar herramientas de monitoreo (PostgreSQL)
--   docker exec -it practicaPostgres psql -U postgres -f /tmp/lab/lab4_6_0_habilitar_monitoreo.sql
--   docker restart practicaPostgres          <- necesario para shared_preload_libraries
--   docker exec -it practicaPostgres psql -U postgres -d bdventas -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;"
-- =====================================================================
ALTER SYSTEM SET shared_preload_libraries = 'pg_stat_statements';  -- estadísticas por consulta
ALTER SYSTEM SET log_min_duration_statement = '50ms';  -- registra en el log las consultas lentas (umbral de laboratorio)
ALTER SYSTEM SET log_lock_waits = on;                  -- registra esperas de bloqueo > deadlock_timeout
ALTER SYSTEM SET track_io_timing = on;                 -- tiempos de E/S en EXPLAIN y estadísticas
SELECT name, setting, pending_restart FROM pg_settings
WHERE name IN ('shared_preload_libraries', 'log_min_duration_statement', 'log_lock_waits', 'track_io_timing');
