// =====================================================================
// Laboratorio 4.4 · Diseño documental y agregaciones (MongoDB)
//   docker exec -it practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_4_agregaciones_diseno.js
// =====================================================================
load(__dirname + "/utilidades.js");
use("BDventas");

function intentarResumen(exp) {
  try { return resumenExplain(exp); } catch (e) { return { nota: "explain sin formato estándar: " + e.message }; }
}

titulo("16. Índice compuesto {estado:1, fecha_venta:-1} y consulta filtrada + ordenada");
db.Ventas.createIndex({ estado: 1, fecha_venta: -1 });   // ya existe desde el lab 4.3 (idempotente)
print("OJO: con 'pagada' en minúscula (como en la guía) no hay coincidencias:",
      db.Ventas.countDocuments({ estado: "pagada" }), "| con 'Pagada':", db.Ventas.countDocuments({ estado: "Pagada" }));

print("\n-- a) Últimas 20 ventas pagadas, CON índice:");
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).limit(20).explain("executionStats")));
print("-- b) Misma consulta SIN índice (hint $natural = recorrido completo):");
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).limit(20).hint({ $natural: 1 }).explain("executionStats")));
print("-- c) Orden ascendente: el mismo índice se recorre en sentido inverso (sin SORT en memoria):");
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: 1 }).limit(20).explain("executionStats")));
print("-- d) Consulta de la guía sin limit (devuelve 35,002 documentos):");
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).explain("executionStats")));
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).hint({ $natural: 1 }).explain("executionStats")));
medirLatencia("top-20 pagadas por fecha, con índice", () => db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).limit(20).toArray());
medirLatencia("top-20 pagadas por fecha, sin índice", () => db.Ventas.find({ estado: "Pagada" }).sort({ fecha_venta: -1 }).limit(20).hint({ $natural: 1 }).toArray(), 100);

titulo("17. Pipeline: ventas pagadas agrupadas por cliente (top 10)");
const pipelineCliente = [
  { $match: { estado: "Pagada" } },
  { $group: { _id: "$idcliente", totalVentas: { $sum: "$importe" }, operaciones: { $sum: 1 } } },
  { $sort: { totalVentas: -1 } },
  { $limit: 10 }
];
printjson(db.Ventas.aggregate(pipelineCliente).toArray());
print("-- explain del pipeline (con el índice compuesto disponible):");
printjson(intentarResumen(db.Ventas.explain("executionStats").aggregate(pipelineCliente)));
print("-- explain del pipeline forzando COLLSCAN:");
printjson(intentarResumen(db.Ventas.explain("executionStats").aggregate(pipelineCliente, { hint: { $natural: 1 } })));
medirLatencia("pipeline por cliente (planificador)", () => db.Ventas.aggregate(pipelineCliente).toArray(), 30);
medirLatencia("pipeline por cliente (COLLSCAN)", () => db.Ventas.aggregate(pipelineCliente, { hint: { $natural: 1 } }).toArray(), 30);

print("\n-- Filtro tardío: agrupar TODO y filtrar después (mismo resultado, más trabajo)");
const pipelineTardio = [
  { $group: { _id: { cliente: "$idcliente", estado: "$estado" }, totalVentas: { $sum: "$importe" }, operaciones: { $sum: 1 } } },
  { $match: { "_id.estado": "Pagada" } },
  { $sort: { totalVentas: -1 } },
  { $limit: 10 }
];
const r1 = db.Ventas.aggregate(pipelineCliente).toArray().map(d => d._id + ":" + d.totalVentas).join(",");
const r2 = db.Ventas.aggregate(pipelineTardio).toArray().map(d => d._id.cliente + ":" + d.totalVentas).join(",");
print("¿Mismo resultado?", r1 === r2);
medirLatencia("pipeline con $match al final", () => db.Ventas.aggregate(pipelineTardio).toArray(), 30);

titulo("18. Dos diseños de documento: referenciado vs desnormalizado");
// --- Colección de clientes (2,500, uno por cada idcliente de Ventas)
db.Clientes.drop();
const segmentos = ["Mayorista", "Minorista", "Gobierno"];
const clientes = [];
for (let i = 1; i <= 2500; i++) {
  clientes.push({ _id: i, nombre: "Cliente " + String(i).padStart(4, "0"),
    correo: "cliente" + i + "@ejemplo.com", segmento: segmentos[i % 3] });
}
db.Clientes.insertMany(clientes);
print("\n-- Índice ÚNICO sobre correo (guía 4.3.3) y prueba de duplicado:");
db.Clientes.createIndex({ correo: 1 }, { unique: true });
try {
  db.Clientes.insertOne({ _id: 9999, nombre: "Duplicado", correo: "cliente1@ejemplo.com", segmento: "Minorista" });
} catch (e) { print("Rechazado como se esperaba ->", e.code, e.errmsg || e.message); }

// --- Versión B: desnormalizada (copia del cliente dentro de cada venta)
db.VentasDesnormalizadas.drop();
db.Ventas.aggregate([
  { $lookup: { from: "Clientes", localField: "idcliente", foreignField: "_id", as: "c" } },
  { $unwind: "$c" },
  { $set: { cliente: { idcliente: "$c._id", nombre: "$c.nombre", segmento: "$c.segmento" } } },
  { $unset: ["c", "idcliente"] },
  { $out: "VentasDesnormalizadas" }
]);
db.VentasDesnormalizadas.createIndex({ estado: 1, fecha_venta: -1 });
db.VentasDesnormalizadas.createIndex({ "cliente.idcliente": 1 });

print("\n-- Documento REFERENCIADO (Ventas) + documento de Clientes:");
printjson(db.Ventas.findOne({ _id: 101 }));
printjson(db.Clientes.findOne({ _id: db.Ventas.findOne({ _id: 101 }).idcliente }));
print("-- Documento DESNORMALIZADO (VentasDesnormalizadas):");
printjson(db.VentasDesnormalizadas.findOne({ _id: 101 }));

const filtro2026 = { estado: "Pagada", fecha_venta: { $gte: ISODate("2026-01-01T00:00:00Z"), $lt: ISODate("2027-01-01T00:00:00Z") } };
const porSegmentoRef = [
  { $match: filtro2026 },
  { $lookup: { from: "Clientes", localField: "idcliente", foreignField: "_id", as: "cliente" } },
  { $unwind: "$cliente" },
  { $group: { _id: "$cliente.segmento", total: { $sum: "$importe" }, operaciones: { $sum: 1 } } },
  { $sort: { _id: 1 } }
];
const porSegmentoDes = [
  { $match: filtro2026 },
  { $group: { _id: "$cliente.segmento", total: { $sum: "$importe" }, operaciones: { $sum: 1 } } },
  { $sort: { _id: 1 } }
];
print("\n-- Lectura: total pagado en 2026 por segmento de cliente");
printjson(db.Ventas.aggregate(porSegmentoRef).toArray());
printjson(db.VentasDesnormalizadas.aggregate(porSegmentoDes).toArray());
medirLatencia("por segmento, referenciado ($lookup)", () => db.Ventas.aggregate(porSegmentoRef).toArray(), 30);
medirLatencia("por segmento, desnormalizado", () => db.VentasDesnormalizadas.aggregate(porSegmentoDes).toArray(), 30);

print("\n-- Escritura: el cliente 101 cambia de nombre (50 repeticiones alternando el nombre)");
const nombres = ["Cliente 0101 SA de CV", "Cliente 0101"];
const u1 = db.Clientes.updateOne({ _id: 101 }, { $set: { nombre: nombres[0] } });
const u2 = db.VentasDesnormalizadas.updateMany({ "cliente.idcliente": 101 }, { $set: { "cliente.nombre": nombres[0] } });
printjson({ referenciado_documentosModificados: u1.modifiedCount, desnormalizado_documentosModificados: u2.modifiedCount });
medirLatencia("actualizar nombre, referenciado (1 doc)",
  i => db.Clientes.updateOne({ _id: 101 }, { $set: { nombre: nombres[i % 2] } }), 50);
medirLatencia("actualizar nombre, desnormalizado (20 docs)",
  i => db.VentasDesnormalizadas.updateMany({ "cliente.idcliente": 101 }, { $set: { "cliente.nombre": nombres[i % 2] } }), 50);
print("Riesgo: si updateMany se interrumpe a la mitad, unas ventas quedan con el nombre viejo y otras con el nuevo.");

print("\n-- Tamaño de cada diseño (fsync fuerza un checkpoint para que storageSize sea real)");
db.adminCommand({ fsync: 1 });
const sV = db.Ventas.stats(), sC = db.Clientes.stats(), sD = db.VentasDesnormalizadas.stats();
printjson({
  referenciado: { Ventas_docBytes: sV.avgObjSize, Clientes_docBytes: sC.avgObjSize,
                  datosMB: MB(sV.size + sC.size), almacenamientoMB: MB(sV.storageSize + sC.storageSize) },
  desnormalizado: { docBytes: sD.avgObjSize, datosMB: MB(sD.size), almacenamientoMB: MB(sD.storageSize) }
});
