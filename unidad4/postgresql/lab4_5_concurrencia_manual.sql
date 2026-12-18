-- =====================================================================
-- Laboratorio 4.5 · Concurrencia controlada (PostgreSQL) — GUÍA MANUAL
-- Abrir TRES ventanas de PowerShell/terminal con:
--   docker exec -it practicaPostgres psql -U postgres -d bdventas
-- y ejecutar los bloques en el orden indicado. (La versión automática con
-- evidencias está en lab4_5_concurrencia_demo.sh)
-- =====================================================================

-- ---------- Preparación (cualquier ventana): anotar valores originales
SELECT id, importe FROM ventas WHERE id IN (1, 2, 3) ORDER BY id;

-- ---------- Paso 20 · Ventana A: transacción abierta sin confirmar
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
-- (NO escribir COMMIT todavía)

-- ---------- Paso 21 · Ventana B: intenta modificar la misma fila (se queda esperando)
UPDATE ventas SET importe = importe + 5 WHERE id = 1;

-- ---------- Paso 21 · Ventana C (monitor): observar la espera
SELECT pid, state, wait_event_type, wait_event, pg_blocking_pids(pid) AS bloqueado_por,
       now() - query_start AS esperando, left(query, 60) AS query
FROM pg_stat_activity WHERE wait_event_type = 'Lock';

SELECT l.pid, l.locktype, l.mode, l.granted, l.transactionid
FROM pg_locks l JOIN pg_stat_activity a USING (pid)
WHERE a.datname = 'bdventas' AND l.locktype IN ('transactionid', 'tuple')
ORDER BY l.pid, l.granted DESC;

-- ---------- Paso 22 · Ventana A: confirmar (o revertir con ROLLBACK)
COMMIT;      -- B se desbloquea al instante. Resultado: importe original + 1 + 5
-- ROLLBACK; -- alternativa: B se desbloquea y el resultado es importe original + 5

-- ---------- Paso 23 · Deadlock (solo en laboratorio): dos filas en orden inverso
-- Ventana A:
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
-- Ventana B:
BEGIN;
UPDATE ventas SET importe = importe + 1 WHERE id = 2;
-- Ventana A (queda esperando a B):
UPDATE ventas SET importe = importe + 1 WHERE id = 2;
-- Ventana B (cierra el ciclo; tras deadlock_timeout = 1 s una de las dos recibe
--            "ERROR: deadlock detected" y su transacción se aborta):
UPDATE ventas SET importe = importe + 1 WHERE id = 1;
-- Ambas ventanas:
ROLLBACK;   -- (la sobreviviente puede usar COMMIT; aquí se revierte para no alterar datos)
-- Ventana C: contador de deadlocks
SELECT deadlocks FROM pg_stat_database WHERE datname = current_database();

-- ---------- Estrategia de mitigación: no esperar indefinidamente
SET lock_timeout = '2s';   -- la sesión que espera recibe un error en vez de bloquearse

-- ---------- Restaurar los valores originales anotados al inicio
-- UPDATE ventas SET importe = <valor_original> WHERE id = 1;  (igual para 2 y 3)
