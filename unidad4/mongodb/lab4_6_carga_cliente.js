// =====================================================================
// lab4_6_carga_cliente.js — cliente de carga para el Laboratorio 4.6.
// Ejecuta el reporte mensual por ciudad durante SEG segundos y guarda sus latencias.
//   Variables: MODO=lento|optimizado  SEG=15  CLIENTE=A  FASE=incidente|mitigado
// =====================================================================
use("BDventas");
const { performance } = require("perf_hooks");
const modo = process.env.MODO || "lento", seg = parseInt(process.env.SEG || "15", 10);
const cliente = process.env.CLIENTE || "?", fase = process.env.FASE || modo;
const pipeline = m => [
  modo === "lento"
    ? { $match: { $expr: { $eq: [{ $dateToString: { format: "%Y-%m", date: "$fecha_venta" } }, "2026-" + String(m).padStart(2, "0")] } } }
    : { $match: { fecha_venta: { $gte: new Date(Date.UTC(2026, m - 1, 1)), $lt: new Date(Date.UTC(2026, m, 1)) } } },
  { $group: { _id: "$ciudad", ventas: { $sum: 1 }, total: { $sum: "$importe" } } },
  { $sort: { _id: 1 } }
];
const lat = [], fin = Date.now() + seg * 1000;
while (Date.now() < fin) {
  const m = 1 + Math.floor(Math.random() * 11), t0 = performance.now();
  db.Ventas.aggregate(pipeline(m)).toArray();
  lat.push(+(performance.now() - t0).toFixed(3));
}
db.MetricasCarga.insertOne({ fase, cliente, modo, segundos: seg, lat });
