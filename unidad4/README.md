# Unidad IV · Desempeño, optimización y monitoreo (PostgreSQL y MongoDB)

Prácticas de los laboratorios 4.1 a 4.7 y del proyecto integrador (pasos 1 a 49) de la guía
*Trabajo Unidad IV*. Se trabajó sobre la base `BDventas` creada con los documentos del docente.

- **Informe:** [`informe/Informe_Unidad_IV_PostgreSQL_MongoDB.docx`](informe/Informe_Unidad_IV_PostgreSQL_MongoDB.docx)
- **Entorno de las mediciones:** PostgreSQL 17.12 y MongoDB 8.0.40 en Docker (contenedores
  `practicaPostgres` y `practicaMongo`) sobre Ubuntu 24.04.5 LTS, 4 vCPU y 15.7 GiB de RAM, 17-dic-2026
  (hora del Pacífico de México, UTC−7; las horas de `evidencias/` están en UTC).

> **Antes de entregar:** la fecha y el equipo de cada laboratorio son los del entorno donde se
> ejecutaron las prácticas (servidor Linux en la nube con Ubuntu 24.04.5 LTS, 4 vCPU, 15.7 GiB de RAM
> y Docker 29.9.3), y las 25 capturas muestran ese mismo entorno. Si el profesor pide datos o capturas
> de la computadora propia, hay que repetir las prácticas ahí. Los scripts `.ps1` no se probaron en
> Windows PowerShell 5.1 (ver el Lab 4.7 del informe).

## Contenido

| Carpeta | Qué hay |
|---|---|
| `postgresql/` | Creación de la base (`01_crea_BDventas.sql`), un script `.sql` por laboratorio, demos de concurrencia e incidente (`.sh`), consultas para `pgbench` (`*.pgbench`) y `pg_latencia.sh` (promedio, p50, p95, p99 y tps). |
| `mongodb/` | `crea_BDventas.js` (script del docente, sin cambios), un script `.js` por laboratorio, `utilidades.js` (funciones de medición y de lectura de planes) y demos `.sh`. |
| `automatizacion/` | Respaldo, restauración de prueba y alertas del Lab 4.7, en Bash (`.sh`) y PowerShell (`.ps1`); `crontab_ejemplo.txt` y `programar_tareas_windows.ps1`. |
| `evidencias/` | Salidas reales de cada script (texto, CSV y logs). Son la fuente de las cifras del informe. |
| `informe/` | Informe en Word; tablero de monitoreo (`tablero_monitoreo.png`) y el script que lo dibuja (`generar_tablero.py`, requiere `pip install matplotlib`); capturas de terminal (`capturas/`) y el script que las genera a partir de `evidencias/` (`generar_capturas.js`, requiere Playwright y, para reducir el tamaño de los PNG, Python con Pillow). |

`automatizacion/respaldos/` guarda los volcados generados por los scripts y está excluida del
repositorio (`.gitignore`): un respaldo no debe publicarse junto con el código.

## Credenciales

Ningún archivo del repositorio contiene contraseñas (regla de la guía: *no incluyas contraseñas en
texto plano ni expongas datos de conexión en repositorios*).

- **PostgreSQL:** los scripts se ejecutan dentro del contenedor como `postgres` con conexión local,
  que en la imagen oficial es `trust` (no pide contraseña); desde fuera del contenedor sí se exige
  (`scram-sha-256`).
- **MongoDB, a mano:** escriba `-u <usuario>` sin `-p`; `mongosh` pide la contraseña
  (`Enter password:`) y no queda en el historial de la terminal.
- **MongoDB, scripts `.sh`:** leen `MONGO_USUARIO` y `MONGO_CLAVE` del entorno:

  ```bash
  export MONGO_USUARIO=<usuario>; read -rs -p "Clave: " MONGO_CLAVE; export MONGO_CLAVE
  ```

- **MongoDB, scripts `.ps1`:** usan esas mismas variables o, si no existen, una credencial cifrada
  con DPAPI que solo el mismo usuario de Windows puede leer (ver `automatizacion/credenciales_mongo.ps1`):

  ```powershell
  Get-Credential -Message "Usuario de MongoDB" | Export-Clixml "$HOME\.bdventas_mongo.xml"
  ```

Limitación conocida: los respaldos de MongoDB entregan la clave a `mongodump` en un archivo temporal
con permisos 600, pero los demos de laboratorio (`mongodb/lab4_5_concurrencia_demo.sh` y
`mongodb/lab4_6_incidente_demo.sh`) la pasan con `-p` a `mongosh`, por lo que se ve en la lista de
procesos mientras corren. Es aceptable en un contenedor de práctica, no en un servidor compartido.

## Cómo repetir las prácticas

Desde esta carpeta (`unidad4/`), con los dos contenedores en ejecución.

1. Copiar los scripts a los contenedores (todos los laboratorios los buscan en `/tmp/lab`):

   ```bash
   docker cp postgresql/. practicaPostgres:/tmp/lab
   docker cp mongodb/. practicaMongo:/tmp/lab
   ```

2. Crear los datos (50,000 ventas en cada motor):

   ```bash
   docker exec -it practicaPostgres psql -U postgres -f /tmp/lab/01_crea_BDventas.sql
   docker exec -it practicaMongo mongosh -u <usuario> --authenticationDatabase admin /tmp/lab/crea_BDventas.js
   ```

3. Ejecutar los laboratorios **en orden** (4.1, 4.2, 4.3, 4.4, 4.5, 4.6, 4.7), porque cada uno deja
   los índices que necesita el siguiente. Ejemplo con el 4.1:

   ```bash
   docker exec -it practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/lab4_1_diagnostico.sql
   docker exec -it practicaMongo mongosh -u <usuario> --authenticationDatabase admin /tmp/lab/lab4_1_diagnostico.js
   ```

4. Antes del Lab 4.6, habilitar `pg_stat_statements` y el registro de consultas lentas (una sola vez):

   ```bash
   docker exec -it practicaPostgres psql -U postgres -f /tmp/lab/lab4_6_0_habilitar_monitoreo.sql
   docker restart practicaPostgres
   docker exec -it practicaPostgres psql -U postgres -d bdventas -c "CREATE EXTENSION IF NOT EXISTS pg_stat_statements;"
   ```

5. Lab 4.7: ejecutar los scripts de `automatizacion/` (ver la tabla de abajo).

Las cifras cambiarán en otro equipo; lo que debe repetirse son las proporciones (por ejemplo,
cuántas veces más rápida es una consulta con índice) y los planes de ejecución.

## Scripts por laboratorio

| Lab | PostgreSQL | MongoDB | Evidencia |
|---|---|---|---|
| Datos | `01_crea_BDventas.sql` | `crea_BDventas.js` | `pg_01_*.txt`, `mongo_01_*.txt` |
| 4.1 Diagnóstico | `lab4_1_diagnostico.sql` | `lab4_1_diagnostico.js` | `*_lab4_1_diagnostico.txt` |
| 4.2 Optimización | `lab4_2_optimizacion.sql` | `lab4_2_optimizacion.js` | `*_lab4_2_optimizacion.txt` |
| 4.3 Índices | `lab4_3_indices.sql` | `lab4_3_indices.js` | `*_lab4_3_indices.txt` |
| 4.4 Diseño y agregaciones | — | `lab4_4_agregaciones_diseno.js` | `mongo_lab4_4_agregaciones_diseno.txt` |
| 4.5 Concurrencia | `lab4_5_concurrencia_manual.sql` (tres ventanas de `psql`) o `lab4_5_concurrencia_demo.sh` | `lab4_5_concurrencia_demo.sh` (usa `lab4_5_cliente.js`) | `*_lab4_5_concurrencia.txt` |
| 4.6 Métricas e integridad | `lab4_6_0_habilitar_monitoreo.sql`, `lab4_6_metricas.sql` | `lab4_6_metricas.js` | `*_lab4_6_metricas.txt`, `pg_lab4_6_0_*.txt` |
| 4.6 Incidente simulado | `lab4_6_incidente_demo.sh` | `lab4_6_incidente_demo.sh` (usa `lab4_6_carga_cliente.js` y `lab4_6_monitor.js`) | `*_lab4_6_incidente.txt`, `*_carga_progreso.csv` |
| 4.7 Automatización | `automatizacion/respaldo_postgresql.sh` | `automatizacion/respaldo_mongodb.sh` | `automatizacion_*.txt`, `registro_respaldos.csv`, `alertas.log` |

Los `.sh` de `postgresql/` y `mongodb/` se ejecutan en el equipo (Linux, macOS, WSL o Git Bash), no
dentro del contenedor; llaman a `docker exec` por su cuenta. Los demos del Lab 4.6 aceptan `CLIENTES` y
`SEG` para cambiar la carga, por ejemplo `CLIENTES=8 SEG=10 bash postgresql/lab4_6_incidente_demo.sh`.

Para medir una consulta con percentiles en PostgreSQL, desde `psql` dentro del contenedor:

```text
\! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 1 300
```

(parámetros: archivo `.pgbench`, clientes y transacciones por cliente).

### Lab 4.7 · Respaldo, restauración y alertas

| Script (`.sh` y `.ps1`) | Qué hace |
|---|---|
| `respaldo_postgresql` | `pg_dump -Fc` en el contenedor, copia al equipo, verifica con `pg_restore --list`, calcula SHA-256, registra en `respaldos/registro_respaldos.csv` y borra respaldos de más de `RETENCION_DIAS` (7). |
| `respaldo_mongodb` | `mongodump --gzip --archive`, verificación con `mongorestore --dryRun`, registro y retención iguales. |
| `restaurar_prueba` | Restaura el último respaldo en `bdventas_restore` / `BDventas_restore` (nunca sobre la base original) y compara filas, sumas de importes e índices. |
| `verificar_alertas` | Reglas R1 (respaldo fallido), R2 (más de 26 h sin respaldo), R3 (respaldo de menos de la mitad del anterior) y R4 (menos de 15 % de disco libre). Escribe `alertas.log`; si existe `NOTIFICAR_CMD`, envía cada alerta con ese comando. El código de salida es el número de alertas. |

Programación: `crontab_ejemplo.txt` (Linux) o `programar_tareas_windows.ps1` (Programador de tareas
de Windows). Los `.ps1` se probaron con PowerShell 7 contra los mismos contenedores; **no** se
probaron en Windows PowerShell 5.1 ni con el Programador de tareas real.

## Notas sobre los datos

- El script del docente crea la colección `Ventas` con **V mayúscula**; `db.ventas` es otra colección
  (vacía). Las diferencias entre la guía y los datos reales están en la sección 3 del informe.
- Los Labs 4.3 y 4.6 insertan y revierten datos: la suma de importes de PostgreSQL al final
  (375,029,059.04) no coincide con la del inicio del informe, y es la que compara la restauración.
