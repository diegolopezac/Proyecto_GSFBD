// =====================================================================
// lab4_6_monitor.js — muestrea throughput (consultas/s; en MongoDB 8.0 los aggregate cuentan en opcounters.query) cada 2 s durante la carga
// e imprime una instantánea de currentOp a los 6 s.   Variables: SEG, FASE
// =====================================================================
use("BDventas");
const seg = parseInt(process.env.SEG || "15", 10), fase = process.env.FASE || "?";
let prev = db.serverStatus().opcounters.query, tPrev = Date.now();
for (let t = 2; t <= seg; t += 2) {
  sleep(2000);
  const ahora = db.serverStatus().opcounters.query, tAhora = Date.now();
  print(`serie,${fase},${t},${((ahora - prev) / ((tAhora - tPrev) / 1000)).toFixed(1)}`);
  prev = ahora; tPrev = tAhora;
  if (t === 6) {
    const ops = db.currentOp({ active: true, ns: "BDventas.Ventas" }).inprog;
    print(`[Monitor t=6 s] operaciones activas sobre BDventas.Ventas: ${ops.length}`);
    printjson(ops.slice(0, 3).map(o => ({ opid: o.opid, op: o.op, ms_en_curso: Math.round((o.microsecs_running || 0) / 1000),
      planSummary: o.planSummary, cliente: o.client })));
  }
}
