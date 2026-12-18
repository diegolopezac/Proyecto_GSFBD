// =====================================================================
// Laboratorio 4.3 · Diseño y evaluación de índices (MongoDB)
//   docker exec -it practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_3_indices.js
// =====================================================================
load(__dirname + "/utilidades.js");
use("BDventas");

const ciudades = ["Culiacan", "Los Mochis", "Guasave", "Guamuchil", "Mazatlan"];
const filtroEstadoFecha = { estado: "Pendiente",
  fecha_venta: { $gte: ISODate("2026-01-01T00:00:00Z"), $lt: ISODate("2026-02-01T00:00:00Z") } };
const estadoFechaMes = m => ({ estado: "Pendiente",
  fecha_venta: { $gte: new Date(Date.UTC(2026, m - 1, 1)), $lt: new Date(Date.UTC(2026, m, 1)) } });
const mesAleatorio = () => Math.floor(Math.random() * 11) + 1;
const clienteAleatorio = () => Math.floor(Math.random() * 2500) + 1;

// Inserta lotes de prueba (con _id > 1,000,000), mide el tiempo y los borra después.
function pruebaInsercion(configuracion, n, repeticiones) {
  const tiempos = [];
  for (let r = 0; r < repeticiones; r++) {
    const lote = [];
    for (let i = 0; i < n; i++) {
      const k = 1000000 + r * n + i;
      lote.push({ _id: k, idcliente: (k % 2500) + 1,
        fecha_venta: new Date(Date.UTC(2025, 0, 1) + (k % 699) * 86400000),
        importe: 120 + (k % 14880), estado: k % 10 < 7 ? "Pagada" : "Pendiente",
        ciudad: ciudades[k % 5] });
    }
    const t0 = performance.now();
    db.Ventas.insertMany(lote, { ordered: false });
    tiempos.push(performance.now() - t0);
    db.Ventas.deleteMany({ _id: { $gte: 1000000 } });
  }
  const r = { configuracion, indices: db.Ventas.getIndexes().length, lote: n,
    mediana_ms: +mediana(tiempos).toFixed(2), tiempos_ms: tiempos.map(t => +t.toFixed(1)) };
  printjson(r);
  return r;
}

titulo("1. ANTES: búsqueda por cliente y por estado + fecha SIN índices específicos");
printjson(db.Ventas.getIndexes().map(i => i.name));
printjson(resumenExplain(db.Ventas.find({ idcliente: 101 }).explain("executionStats")));
printjson(resumenExplain(db.Ventas.find(filtroEstadoFecha).explain("executionStats")));
medirLatencia("cliente, sin índice", () => db.Ventas.find({ idcliente: clienteAleatorio() }).toArray());
medirLatencia("estado+fecha, sin índice", () => db.Ventas.find(estadoFechaMes(mesAleatorio())).toArray());

titulo("Inserción de prueba ANTES de agregar índices (5 lotes de 10,000 documentos)");
pruebaInsercion("solo _id (1 índice)", 10000, 5);

titulo("2. Se crean un índice simple y uno compuesto (guía 4.3.1 y 4.3.2)");
db.Ventas.createIndex({ idcliente: 1 });
db.Ventas.createIndex({ estado: 1, fecha_venta: -1 });
printjson(db.Ventas.getIndexes().map(i => i.name));

titulo("3. DESPUÉS: mismas consultas");
printjson(resumenExplain(db.Ventas.find({ idcliente: 101 }).explain("executionStats")));
printjson(resumenExplain(db.Ventas.find(filtroEstadoFecha).explain("executionStats")));
medirLatencia("cliente, con índice", () => db.Ventas.find({ idcliente: clienteAleatorio() }).toArray());
medirLatencia("estado+fecha, con índice", () => db.Ventas.find(estadoFechaMes(mesAleatorio())).toArray());

titulo("4. Costo de escritura con 3 índices y con 5 índices");
pruebaInsercion("_id + idcliente + estado_fecha (3 índices)", 10000, 5);
db.Ventas.createIndex({ ciudad: 1 });
db.Ventas.createIndex({ importe: 1 });
pruebaInsercion("_id + 4 secundarios (5 índices)", 10000, 5);
const st = db.Ventas.stats();
printjson({ datosMB: MB(st.size), almacenamientoMB: MB(st.storageSize),
  indicesMB: MB(st.totalIndexSize), tamanoPorIndiceKB: Object.fromEntries(
    Object.entries(st.indexSizes).map(([k, v]) => [k, Math.round(v / 1024)])) });

titulo("5. Cuándo NO crear índices: estado tiene 2 valores (70% Pagada / 30% Pendiente)");
print("En MongoDB 8.0, si existe un índice aplicable, el planificador no evalúa COLLSCAN como candidato:");
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).explain("executionStats")));
printjson(resumenExplain(db.Ventas.find({ estado: "Pagada" }).hint({ $natural: 1 }).explain("executionStats")));
medirLatencia("estado=Pagada usando índice", () => db.Ventas.find({ estado: "Pagada" }).toArray(), 50);
medirLatencia("estado=Pagada con COLLSCAN ($natural)", () => db.Ventas.find({ estado: "Pagada" }).hint({ $natural: 1 }).toArray(), 50);
printjson(resumenExplain(db.Ventas.find({ ciudad: "Culiacan" }).explain("executionStats")));
medirLatencia("ciudad=Culiacan usando índice", () => db.Ventas.find({ ciudad: "Culiacan" }).toArray(), 50);
medirLatencia("ciudad=Culiacan con COLLSCAN", () => db.Ventas.find({ ciudad: "Culiacan" }).hint({ $natural: 1 }).toArray(), 50);

titulo("Uso real de cada índice ($indexStats) durante el laboratorio");
printjson(db.Ventas.aggregate([{ $indexStats: {} }]).toArray().map(i => ({ indice: i.name, usos: i.accesses.ops })));

titulo("6. Conjunto mínimo propuesto: _id + idcliente_1 + estado_1_fecha_venta_-1");
db.Ventas.dropIndex("ciudad_1");
db.Ventas.dropIndex("importe_1");
printjson(db.Ventas.getIndexes().map(i => ({ nombre: i.name, clave: i.key })));
print("Documentos:", db.Ventas.countDocuments(), "| max _id:", db.Ventas.find().sort({ _id: -1 }).limit(1).toArray()[0]._id);
