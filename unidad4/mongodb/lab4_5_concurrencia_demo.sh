#!/usr/bin/env bash
# =====================================================================
# lab4_5_concurrencia_demo.sh — Laboratorio 4.5 (MongoDB), versión automática.
# Lanza dos clientes mongosh simultáneos sobre el mismo documento.
# Credenciales por variables de entorno (no se guardan en el script):
#   export MONGO_USUARIO=...  MONGO_CLAVE=...
#   bash lab4_5_concurrencia_demo.sh
# =====================================================================
set -u
C=${MONGO_CONTENEDOR:-practicaMongo}
: "${MONGO_USUARIO:?Defina MONGO_USUARIO}" "${MONGO_CLAVE:?Defina MONGO_CLAVE}"
N=${N:-2000}
msh() { docker exec "$C" mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin "$@"; }
cliente() {  # cliente <modo> <nombre>
  docker exec -e MODO="$1" -e CLIENTE="$2" -e N="$N" "$C" \
    mongosh --quiet -u "$MONGO_USUARIO" -p "$MONGO_CLAVE" --authenticationDatabase admin /tmp/lab/lab4_5_cliente.js
}

for MODO in inc leer_escribir optimista; do
  echo
  echo "== Modo '$MODO': 2 clientes simultáneos x $N incrementos (valor esperado: $((2 * N)))"
  msh --eval 'use("BDventas"); db.Contadores.drop(); db.Contadores.insertOne({ _id: "ventas_del_dia", total: 0 }); print("contador inicial:", db.Contadores.findOne().total)'
  cliente "$MODO" A & cliente "$MODO" B & wait
  msh --eval "use('BDventas'); const t = db.Contadores.findOne().total; print('contador final:', t, '| actualizaciones perdidas:', $((2 * N)) - t)"
done

echo
echo "== findOneAndUpdate: incremento atómico que además devuelve el valor nuevo"
msh --eval 'use("BDventas"); printjson(db.Contadores.findOneAndUpdate({ _id: "ventas_del_dia" }, { $inc: { total: 1 } }, { returnDocument: "after" }))'

echo
echo "== Transacción multidocumento en un servidor standalone (sin replica set)"
msh --eval '
use("BDventas");
// 1) Desde el driver: rechaza la transacción antes de enviarla
const s = db.getMongo().startSession();
try {
  s.startTransaction();
  s.getDatabase("BDventas").Contadores.updateOne({ _id: "ventas_del_dia" }, { $inc: { total: 1 } });
  s.commitTransaction();
} catch (e) { print("Driver   ->", e.message); } finally { s.endSession(); }
// 2) Enviando el comando transaccional directo al servidor
try {
  db.runCommand({ update: "Contadores", updates: [{ q: { _id: "ventas_del_dia" }, u: { $inc: { total: 1 } } }],
    lsid: { id: UUID() }, txnNumber: Long("1"), startTransaction: true, autocommit: false });
} catch (e) { print("Servidor ->", e.codeName, "(código " + e.code + "):", e.message); }
print("Conclusión: las transacciones multidocumento requieren replica set o clúster fragmentado.");'
