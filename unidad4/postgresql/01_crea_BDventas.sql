-- =====================================================================
-- 01_crea_BDventas.sql
-- Creación de la base de datos bdventas y la tabla Ventas en PostgreSQL
-- (sigue el documento "CREACIÓN DE BASE DE DATOS Y TABLA EN POSTGRESQL")
--
-- Ejecución (desde PowerShell o terminal, contenedor "practicaPostgres"):
--   docker cp 01_crea_BDventas.sql practicaPostgres:/tmp/01_crea_BDventas.sql
--   docker exec -it practicaPostgres psql -U postgres -f /tmp/01_crea_BDventas.sql
-- =====================================================================
\set ON_ERROR_STOP on
\timing on

SELECT version();

-- Para poder repetir la práctica (equivalente al db.Ventas.drop() del script de Mongo).
-- ¡Borra la base de práctica! No usar nunca en producción.
DROP DATABASE IF EXISTS bdventas WITH (FORCE);

-- Paso 2
CREATE DATABASE bdventas;

-- Paso 3
\c bdventas

-- Paso 4: tabla Ventas (sin comillas, PostgreSQL la guarda como "ventas")
CREATE TABLE Ventas (
  id SERIAL PRIMARY KEY,
  idcliente INT NOT NULL,
  fecha_venta DATE NOT NULL,
  importe NUMERIC(10, 2) NOT NULL,
  estado VARCHAR(15) NOT NULL CHECK (estado IN ('Pagada', 'Pendiente')),
  ciudad VARCHAR(30) NOT NULL CHECK (ciudad IN ('Culiacan', 'Los Mochis', 'Guasave', 'Guamuchil', 'Mazatlan'))
);

-- OPCIONAL (no está en el documento del profesor): fija la semilla de random()
-- para que los 50,000 registros sean reproducibles en PostgreSQL 15 o superior.
-- Si se omite, cada ejecución genera datos distintos.
SELECT setseed(0.2026);

-- Paso 5: insertar 50,000 registros aleatorios
INSERT INTO Ventas (idcliente, fecha_venta, importe, estado, ciudad)
SELECT
  floor(random() * 2000 + 1)::INT,
  DATE '2025-01-01' + floor(random() * 699)::INT,
  round((random() * 14950 + 50)::NUMERIC, 2),
  (ARRAY['Pagada', 'Pendiente'])[floor(random() * 2 + 1)::INT],
  (ARRAY['Culiacan', 'Los Mochis', 'Guasave', 'Guamuchil', 'Mazatlan'])[floor(random() * 5 + 1)::INT]
FROM generate_series(1, 50000);

-- Paso 6: verificación
-- (el documento usa "select * from ventas;" — aquí se limita a 5 filas para no
--  imprimir 50,000 líneas; el conteo confirma el total)
SELECT * FROM ventas ORDER BY id LIMIT 5;
SELECT COUNT(*) AS total_registros FROM ventas;
SELECT ciudad, COUNT(*) AS total_ventas FROM ventas GROUP BY ciudad ORDER BY ciudad;

-- Verificaciones adicionales (rango de fechas e importes, estados)
SELECT MIN(fecha_venta) AS fecha_minima, MAX(fecha_venta) AS fecha_maxima,
       MIN(importe) AS importe_minimo, MAX(importe) AS importe_maximo
FROM ventas;
SELECT estado, COUNT(*) AS cantidad, SUM(importe) AS total_importe
FROM ventas GROUP BY estado ORDER BY estado;
