// =====================================================================
// Laboratorio 4.1 · Diagnóstico inicial (MongoDB)
// Ejecución:
//   docker cp ./mongodb/. practicaMongo:/tmp/lab/
//   docker exec -it practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_1_diagnostico.js
// IMPORTANTE: el script del profesor crea la colección "Ventas" (con V mayúscula).
// MongoDB distingue mayúsculas: db.ventas (minúscula) es otra colección, vacía.
// =====================================================================
load(__dirname + "/utilidades.js");
use("BDventas");

titulo("0. Motor, versión y configuración relevante");
const ss0 = db.serverStatus();
const host = db.hostInfo();
printjson({
  version: db.version(),
  motorAlmacenamiento: ss0.storageEngine.name,
  cacheWiredTigerConfiguradaMB: MB(ss0.wiredTiger.cache["maximum bytes configured"]),
  memoriaHostMB: host.system.memSizeMB,
  nucleos: host.system.numCores,
  topologia: db.hello().setName ? "replica set" : "standalone (sin réplicas)"
});

titulo("1. Índices existentes (línea base: solo _id)");
printjson(db.Ventas.getIndexes());
print("Documentos en db.Ventas:", db.Ventas.countDocuments(), "| en db.ventas (minúscula):", db.ventas.countDocuments());

titulo("2. Consulta por cliente: executionStats (guía 4.1.1)");
printjson(resumenExplain(db.Ventas.find({ idcliente: 101 }).explain("executionStats")));
print("Documentos devueltos para idcliente 101:", db.Ventas.countDocuments({ idcliente: 101 }));

titulo("3. Tiempo de respuesta repetido: 300 ejecuciones, cliente aleatorio 1..2500");
medirLatencia("find({idcliente}) sin índice",
  () => db.Ventas.find({ idcliente: Math.floor(Math.random() * 2500) + 1 }).toArray(), 300);

titulo("4. Throughput (guía 4.1.2): dos muestras de opcounters separadas por una carga conocida");
const op1 = db.serverStatus().opcounters, t1 = Date.now();
for (let i = 0; i < 1000; i++) db.Ventas.find({ idcliente: (i % 2500) + 1 }).toArray();
const op2 = db.serverStatus().opcounters, t2 = Date.now();
printjson({
  consultas_en_intervalo: op2.query - op1.query,
  segundos: (t2 - t1) / 1000,
  consultas_por_segundo: +((op2.query - op1.query) / ((t2 - t1) / 1000)).toFixed(1)
});
print("opcounters acumulados:"); printjson(op2);

titulo("5. Conexiones, memoria y caché WiredTiger (guía 4.1.3)");
const ss = db.serverStatus();
printjson({ conexiones: ss.connections });
printjson({ memoriaMB: ss.mem });
const c = ss.wiredTiger.cache;
printjson({
  cacheEnUsoMB: MB(c["bytes currently in the cache"]),
  cacheMaximaMB: MB(c["maximum bytes configured"]),
  cacheUsoPct: +(100 * c["bytes currently in the cache"] / c["maximum bytes configured"]).toFixed(2),
  paginasLeidasHaciaCache: c["pages read into cache"],
  paginasSolicitadasACache: c["pages requested from the cache"]
});

titulo("6. Operaciones activas (currentOp)");
printjson(db.currentOp({ active: true }).inprog.map(o => ({
  opid: o.opid, op: o.op, ns: o.ns, segundos: o.secs_running, descripcion: o.desc
})));

titulo("7. Tamaño de la base y de la colección");
const st = db.stats();
printjson({ colecciones: st.collections, objetos: st.objects,
  datosMB: MB(st.dataSize), almacenamientoMB: MB(st.storageSize),
  indicesMB: MB(st.indexSize), totalMB: MB(st.totalSize) });
const cs = db.Ventas.stats();
printjson({ count: cs.count, tamanoPromedioDocBytes: cs.avgObjSize, datosMB: MB(cs.size),
  almacenamientoMB: MB(cs.storageSize), nindexes: cs.nindexes,
  indicesMB: MB(cs.totalIndexSize), tamanoPorIndice: cs.indexSizes });
