// =====================================================================
// Laboratorio 4.6 · Métricas, validación y alertas (MongoDB)
//   docker exec -it practicaMongo mongosh -u <usuario> -p <contraseña> --authenticationDatabase admin /tmp/lab/lab4_6_metricas.js
// =====================================================================
load(__dirname + "/utilidades.js");
use("BDventas");
const ss = db.serverStatus();

titulo("31.a Disponibilidad");
printjson({ ping: db.adminCommand({ ping: 1 }).ok, version: ss.version, host: ss.host,
  tiempoActivoSeg: ss.uptime, topologia: db.hello().setName ? "replica set" : "standalone (sin réplicas: no hay métrica de retraso de replicación)" });

titulo("31.b Almacenamiento");
const st = db.stats();
printjson({ base: st.db, colecciones: st.collections, documentos: st.objects, datosMB: MB(st.dataSize),
  almacenamientoMB: MB(st.storageSize), indicesMB: MB(st.indexSize), totalMB: MB(st.totalSize),
  discoUsadoPct: +(100 * st.fsUsedSize / st.fsTotalSize).toFixed(1), discoTotalGB: +(st.fsTotalSize / 1073741824).toFixed(1) });
db.getCollectionNames().filter(n => !n.startsWith("system.")).forEach(n => {
  const c = db.getCollection(n).stats();
  print(`  ${n.padEnd(22)} docs=${String(c.count).padStart(6)}  datos=${MB(c.size)} MB  almacenamiento=${MB(c.storageSize)} MB  índices=${c.nindexes} (${MB(c.totalIndexSize)} MB)`);
});

titulo("31.c Conexiones");
const cx = ss.connections;
printjson({ actuales: cx.current, disponibles: cx.available, activas: cx.active,
  usoPct: +(100 * cx.current / (cx.current + cx.available)).toFixed(2), totalCreadas: cx.totalCreated, rechazadas: cx.rejected });

titulo("31.d Operaciones y latencia promedio por tipo (contadores acumulados)");
printjson(ss.opcounters);
const ol = ss.opLatencies;
printjson(Object.fromEntries(["reads", "writes", "commands"].map(k =>
  [k, { operaciones: ol[k].ops, latenciaPromedio_ms: ol[k].ops > 0 ? +(ol[k].latency / ol[k].ops / 1000).toFixed(3) : 0 }])));

titulo("31.e Memoria y caché WiredTiger");
const w = ss.wiredTiger.cache;
printjson({ residenteMB: ss.mem.resident, cacheEnUsoMB: MB(w["bytes currently in the cache"]),
  cacheMaximaMB: MB(w["maximum bytes configured"]),
  cacheUsoPct: +(100 * w["bytes currently in the cache"] / w["maximum bytes configured"]).toFixed(2),
  cacheSuciaPct: +(100 * w["tracked dirty bytes in the cache"] / w["maximum bytes configured"]).toFixed(3),
  paginasLeidasDesdeDisco: w["pages read into cache"], paginasSolicitadas: w["pages requested from the cache"] });
if (ss.globalLock && ss.globalLock.currentQueue) printjson({ colaEspera: ss.globalLock.currentQueue });

titulo("31.f Operaciones activas (currentOp) y uso de índices ($indexStats)");
printjson(db.currentOp({ active: true, ns: /^BDventas\./ }).inprog.map(o => ({ op: o.op, ns: o.ns, ms: Math.round((o.microsecs_running || 0) / 1000), plan: o.planSummary })));
db.getCollectionNames().filter(n => !n.startsWith("system.")).forEach(n =>
  db.getCollection(n).aggregate([{ $indexStats: {} }]).toArray().forEach(i =>
    print(`  ${n.padEnd(22)} ${i.name.padEnd(28)} usos=${i.accesses.ops}`)));

titulo("31.g Perfilador de consultas lentas");
printjson(db.getProfilingStatus());
print("Documentos en system.profile:", db.system.profile.countDocuments());

titulo("4.6.7 Validación de integridad (en MongoDB no existe DBCC; se usa validate)");
const v = db.runCommand({ validate: "Ventas" });
printjson({ coleccion: v.ns, valida: v.valid, registros: v.nrecords, indices: v.nIndexes,
  clavesPorIndice: v.keysPerIndex, errores: v.errors, advertencias: v.warnings });

titulo("33. Evaluación de reglas de alerta (OK / ALERTA)");
const hace5min = new Date(Date.now() - 5 * 60 * 1000);
const lentas = db.system.profile.countDocuments({ ts: { $gte: hace5min }, millis: { $gte: 100 } });
const reglas = [
  ["A1 Conexiones >= 80% del máximo", +(100 * cx.current / (cx.current + cx.available)).toFixed(2) + " %", 100 * cx.current / (cx.current + cx.available) >= 80, "alta"],
  ["A2 Operaciones > 100 ms en 5 min (profiler)", lentas, lentas > 10, "alta"],
  ["A3 Disco usado >= 85 %", +(100 * st.fsUsedSize / st.fsTotalSize).toFixed(1) + " %", st.fsUsedSize / st.fsTotalSize >= 0.85, "crítica"],
  ["A4 Caché WiredTiger sucia >= 5 %", +(100 * w["tracked dirty bytes in the cache"] / w["maximum bytes configured"]).toFixed(3) + " %",
    w["tracked dirty bytes in the cache"] / w["maximum bytes configured"] >= 0.05, "media"],
  ["A5 Conexiones rechazadas", cx.rejected, cx.rejected > 0, "media"]
];
reglas.forEach(([regla, valor, disparada, sev]) => print(`  ${regla.padEnd(46)} valor=${String(valor).padEnd(10)} ${disparada ? "ALERTA (" + sev + ")" : "OK"}`));
