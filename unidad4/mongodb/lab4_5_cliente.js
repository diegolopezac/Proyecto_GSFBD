// =====================================================================
// lab4_5_cliente.js — un "cliente" que incrementa un contador N veces.
// Se lanzan DOS a la vez (dos ventanas de PowerShell o el script demo):
//   docker exec -e MODO=inc -e CLIENTE=A -e N=2000 practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_5_cliente.js
// MODO = inc         -> actualización atómica con $inc (correcto)
//        leer_escribir -> lee el valor, suma 1 en la aplicación y escribe con $set (pierde actualizaciones)
//        optimista   -> lee y escribe solo si nadie cambió el valor (reintenta si falla)
// =====================================================================
use("BDventas");
const modo = process.env.MODO || "inc";
const cliente = process.env.CLIENTE || "?";
const n = parseInt(process.env.N || "2000", 10);
let reintentos = 0;
const t0 = Date.now();
for (let i = 0; i < n; i++) {
  if (modo === "inc") {
    db.Contadores.updateOne({ _id: "ventas_del_dia" }, { $inc: { total: 1 } });
  } else if (modo === "leer_escribir") {
    const doc = db.Contadores.findOne({ _id: "ventas_del_dia" });
    db.Contadores.updateOne({ _id: "ventas_del_dia" }, { $set: { total: doc.total + 1 } });
  } else if (modo === "optimista") {
    while (true) {
      const doc = db.Contadores.findOne({ _id: "ventas_del_dia" });
      const r = db.Contadores.updateOne({ _id: "ventas_del_dia", total: doc.total },
                                        { $set: { total: doc.total + 1 } });
      if (r.modifiedCount === 1) break;
      reintentos++;
    }
  }
}
print(`[Cliente ${cliente}] modo=${modo} operaciones=${n} reintentos=${reintentos} tiempo=${Date.now() - t0} ms`);
