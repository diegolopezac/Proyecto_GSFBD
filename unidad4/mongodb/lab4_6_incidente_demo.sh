#!/usr/bin/env bash
# =====================================================================
# lab4_6_incidente_demo.sh — Laboratorio 4.6 (MongoDB): carga controlada con
# perfilador activo, diagnóstico, mitigación y validación.
#   export MONGO_USUARIO=...  MONGO_CLAVE=...   (no se guardan en el script)
#   bash lab4_6_incidente_demo.sh      [CLIENTES=8 SEG=15]
# Genera ../evidencias/mongo_carga_progreso.csv (consultas/s cada 2 s).
# =====================================================================
set -u
C=${MONGO_CONTENEDOR:-practicaMongo}
: "${MONGO_USUARIO:?Defina MONGO_USUARIO}" "${MONGO_CLAVE:?Defina MONGO_CLAVE}"
CLIENTES=${CLIENTES:-8}; SEG=${SEG:-15}
CSV=${CSV:-$(dirname "$0")/../evidencias/mongo_carga_progreso.csv}
mongo() { docker exec "$C" mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin "$@"; }
carga() {  # carga <modo> <fase>
  for i in $(seq 1 "$CLIENTES"); do
    docker exec -e MODO="$1" -e FASE="$2" -e SEG="$SEG" -e CLIENTE="C$i" "$C" \
      mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin /tmp/lab/lab4_6_carga_cliente.js &
  done
  docker exec -e FASE="$2" -e SEG="$SEG" "$C" \
    mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin /tmp/lab/lab4_6_monitor.js > /tmp/monitor_$$.txt &
  sleep 7
  echo "[Monitor t≈6 s] CPU del contenedor: $(docker stats --no-stream --format '{{.CPUPerc}}  MEM={{.MemUsage}}' "$C" | tr -d '\000' | sed 's/\x1b\[[0-9;?]*[a-zA-Z]//g')"
  wait
  grep -v '^serie' /tmp/monitor_$$.txt
  grep '^serie' /tmp/monitor_$$.txt | cut -d, -f2- | tee -a "$CSV" | sed "s/^/  consultas\/s: /"
  rm -f /tmp/monitor_$$.txt
}
resumen() {  # resumen <fase>: latencias combinadas de todos los clientes con $percentile
  mongo --eval "use('BDventas'); printjson(db.MetricasCarga.aggregate([
    { \$match: { fase: '$1' } }, { \$unwind: '\$lat' },
    { \$group: { _id: '\$fase', operaciones: { \$sum: 1 }, promedio_ms: { \$avg: '\$lat' },
        pct: { \$percentile: { input: '\$lat', p: [0.5, 0.95, 0.99], method: 'approximate' } } } },
    { \$project: { operaciones: 1, ops_por_seg: { \$round: [{ \$divide: ['\$operaciones', $SEG] }, 1] },
        promedio_ms: { \$round: ['\$promedio_ms', 2] }, p50_ms: { \$round: [{ \$arrayElemAt: ['\$pct', 0] }, 2] },
        p95_ms: { \$round: [{ \$arrayElemAt: ['\$pct', 1] }, 2] }, p99_ms: { \$round: [{ \$arrayElemAt: ['\$pct', 2] }, 2] } } }
  ]).toArray())"
}

echo "fase,segundo,consultas_por_seg" > "$CSV"
echo "== Fase 0: preparación — perfilador nivel 1 (registra operaciones >= 50 ms)"
mongo --eval '
use("BDventas");
db.MetricasCarga.drop();
try { db.Ventas.dropIndex("fecha_venta_1"); } catch (e) {}       // por si quedó de una ejecución anterior
db.setProfilingLevel(0); db.system.profile.drop();
printjson(db.setProfilingLevel(1, { slowms: 50 }));
printjson(db.Ventas.getIndexes().map(i => i.name));'

echo
echo "== Fase 1: INCIDENTE simulado — $CLIENTES clientes ejecutan el reporte mensual durante $SEG s"
carga lento incidente
resumen incidente

echo
echo "== Fase 2: DIAGNÓSTICO con el perfilador (system.profile) y explain"
mongo --eval '
use("BDventas");
printjson(db.system.profile.aggregate([
  { $match: { ns: "BDventas.Ventas" } },
  { $group: { _id: { op: "$op", plan: "$planSummary" }, lentas: { $sum: 1 }, promedio_ms: { $avg: "$millis" },
              max_ms: { $max: "$millis" }, docsExaminados: { $avg: "$docsExamined" }, clavesExaminadas: { $avg: "$keysExamined" } } },
  { $sort: { lentas: -1 } }]).toArray());
const lenta = db.system.profile.findOne({ ns: "BDventas.Ventas" }, { "command.pipeline": 1, millis: 1, planSummary: 1, docsExamined: 1, nreturned: 1 });
printjson(lenta);
load("/tmp/lab/utilidades.js");
printjson(resumenExplain(db.Ventas.explain("executionStats").aggregate(lenta.command.pipeline)));'

echo
echo "== Fase 3: MITIGACIÓN — índice en fecha_venta + reporte reescrito por rango"
mongo --eval '
use("BDventas");
db.Ventas.createIndex({ fecha_venta: 1 });
load("/tmp/lab/utilidades.js");
printjson(resumenExplain(db.Ventas.explain("executionStats").aggregate([
  { $match: { fecha_venta: { $gte: ISODate("2026-01-01"), $lt: ISODate("2026-02-01") } } },
  { $group: { _id: "$ciudad", ventas: { $sum: 1 }, total: { $sum: "$importe" } } }, { $sort: { _id: 1 } }])));
db.setProfilingLevel(0); db.system.profile.drop(); db.setProfilingLevel(1, { slowms: 50 });'

echo
echo "== Fase 4: VALIDACIÓN — misma carga ($CLIENTES clientes, $SEG s) con el reporte optimizado"
carga optimizado mitigado
resumen mitigado
mongo --eval 'use("BDventas"); print("Operaciones lentas (>= 50 ms) registradas tras la mitigación:", db.system.profile.countDocuments({ ns: "BDventas.Ventas" }));
db.setProfilingLevel(0); print("Perfilador desactivado (nivel 0)."); db.MetricasCarga.drop(); print("Colección MetricasCarga eliminada.");'
