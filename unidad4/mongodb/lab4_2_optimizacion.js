// =====================================================================
// Laboratorio 4.2 · Optimización comparativa (MongoDB)
//   docker exec -it practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_2_optimizacion.js
// Consulta de estudio: "ventas de enero de 2026" (igual que en PostgreSQL).
// =====================================================================
load(__dirname + "/utilidades.js");
use("BDventas");

const filtroFuncion = { $expr: { $and: [
  { $eq: [{ $year: "$fecha_venta" }, 2026] },
  { $eq: [{ $month: "$fecha_venta" }, 1] } ] } };
const filtroRango = { fecha_venta: { $gte: ISODate("2026-01-01T00:00:00Z"), $lt: ISODate("2026-02-01T00:00:00Z") } };
const proyeccion = { _id: 0, idcliente: 1, importe: 1 };

// Versiones con mes aleatorio de 2026 para medir latencia
const funcionMes = m => ({ $expr: { $and: [{ $eq: [{ $year: "$fecha_venta" }, 2026] }, { $eq: [{ $month: "$fecha_venta" }, m] }] } });
const rangoMes = m => ({ fecha_venta: { $gte: new Date(Date.UTC(2026, m - 1, 1)), $lt: new Date(Date.UTC(2026, m, 1)) } });
const mesAleatorio = () => Math.floor(Math.random() * 11) + 1;

titulo("1. Volumen de datos (se requieren al menos 10,000 ventas)");
print("Total de ventas:", db.Ventas.countDocuments());

titulo("2. ANTES: búsqueda sin índice, con funciones ($year/$month) sobre el campo");
printjson(resumenExplain(db.Ventas.find(filtroFuncion).explain("executionStats")));

titulo("3. Reescritura: rango semiabierto + proyección limitada");
printjson(resumenExplain(db.Ventas.find(filtroRango, proyeccion).explain("executionStats")));
print("Misma semántica -> con función:", db.Ventas.countDocuments(filtroFuncion),
      "| con rango:", db.Ventas.countDocuments(filtroRango));

titulo("Tiempo de respuesta SIN índice (300 ejecuciones, mes aleatorio de 2026)");
medirLatencia("función $year/$month, sin índice", () => db.Ventas.find(funcionMes(mesAleatorio())).toArray());
medirLatencia("rango + proyección, sin índice", () => db.Ventas.find(rangoMes(mesAleatorio()), proyeccion).toArray());

titulo("4. ¿Qué forma de la consulta puede usar un índice en fecha_venta? (índice temporal)");
db.Ventas.createIndex({ fecha_venta: 1 }, { name: "idx_fecha_tmp" });
printjson(resumenExplain(db.Ventas.find(filtroFuncion).explain("executionStats")));
printjson(resumenExplain(db.Ventas.find(filtroRango, proyeccion).explain("executionStats")));
medirLatencia("función $year/$month, con índice", () => db.Ventas.find(funcionMes(mesAleatorio())).toArray());
medirLatencia("rango + proyección, con índice", () => db.Ventas.find(rangoMes(mesAleatorio()), proyeccion).toArray());

titulo("5. Proyección limitada + índice que cubre la consulta (PROJECTION_COVERED)");
db.Ventas.createIndex({ fecha_venta: 1, idcliente: 1, importe: 1 }, { name: "idx_fecha_cubre_tmp" });
printjson(resumenExplain(db.Ventas.find(filtroRango, proyeccion).hint("idx_fecha_cubre_tmp").explain("executionStats")));
medirLatencia("rango + proyección, índice que cubre",
  () => db.Ventas.find(rangoMes(mesAleatorio()), proyeccion).hint("idx_fecha_cubre_tmp").toArray());

titulo("6. 'Estadísticas' del optimizador en MongoDB");
print("MongoDB no guarda histogramas como PostgreSQL (no existe ANALYZE). Elige el plan");
print("probando los planes candidatos (trial period) y guarda el ganador en la caché de planes.");
db.Ventas.find(filtroRango, proyeccion).toArray();
const cache = db.Ventas.getPlanCache().list();
printjson(cache.map(e => ({ queryHash: e.queryHash, planCacheKey: e.planCacheKey, activo: e.isActive,
  trabajoEstimado: e.works, planes: (e.creationExecStats || []).length })));
const ex = db.Ventas.find(filtroRango, proyeccion).explain("allPlansExecution");
printjson({ planGanador: etapasPlan(ex.queryPlanner.winningPlan),
  candidatosEvaluados: ex.executionStats.allPlansExecution.map(p => ({
    nReturned: p.nReturned, keysExamined: p.totalKeysExamined, docsExamined: p.totalDocsExamined })) });
print("Limpieza de la caché de planes (equivale a forzar una nueva evaluación):");
db.Ventas.getPlanCache().clear();
print("entradas en caché después de clear():", db.Ventas.getPlanCache().list().length);
const cs = db.Ventas.stats();
printjson({ count: cs.count, tamanoPromedioDocBytes: cs.avgObjSize, indices: cs.indexSizes });

titulo("7. Limpieza: se eliminan los índices temporales del laboratorio");
db.Ventas.dropIndex("idx_fecha_tmp");
db.Ventas.dropIndex("idx_fecha_cubre_tmp");
printjson(db.Ventas.getIndexes().map(i => i.name));
