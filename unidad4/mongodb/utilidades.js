// =====================================================================
// utilidades.js — funciones de apoyo para los laboratorios de MongoDB.
// Cada laboratorio la carga con:  load(__dirname + "/utilidades.js");
// =====================================================================
const { performance } = require("perf_hooks");

globalThis.titulo = function (texto) {
  print("\n== " + texto);
};

// Recorre el árbol del plan (motor clásico o SBE) y devuelve sus etapas.
// Ejemplo: "FETCH <- IXSCAN(idcliente_1)"
globalThis.etapasPlan = function (plan) {
  const etapas = [];
  (function recorrer(nodo) {
    if (!nodo || typeof nodo !== "object") return;
    if (nodo.queryPlan) return recorrer(nodo.queryPlan);
    if (nodo.stage) etapas.push(nodo.stage + (nodo.indexName ? "(" + nodo.indexName + ")" : ""));
    if (nodo.inputStage) recorrer(nodo.inputStage);
    if (nodo.inputStages) nodo.inputStages.forEach(recorrer);
  })(plan);
  return etapas.join(" <- ");
};

// Resume la salida de explain("executionStats") de find() o aggregate().
globalThis.resumenExplain = function (exp) {
  let qp = exp.queryPlanner, es = exp.executionStats;
  if (!qp && exp.stages) {                       // aggregate con etapa $cursor
    const cursor = exp.stages[0].$cursor;
    qp = cursor.queryPlanner; es = cursor.executionStats;
  }
  const resumen = {
    planGanador: etapasPlan(qp.winningPlan),
    planesRechazados: (qp.rejectedPlans || []).length,
    nReturned: es.nReturned,
    totalKeysExamined: es.totalKeysExamined,
    totalDocsExamined: es.totalDocsExamined,
    executionTimeMillis: es.executionTimeMillis
  };
  if (exp.stages) resumen.etapasPipeline = exp.stages.map(s => Object.keys(s)[0]).join(" -> ");
  return resumen;
};

// Ejecuta fn() n veces y reporta promedio, p50, p95, p99, máximo y operaciones/s.
globalThis.medirLatencia = function (nombre, fn, n) {
  n = n || 300;
  for (let i = 0; i < 10; i++) fn(i);           // calentamiento
  const tiempos = [];
  const inicio = performance.now();
  for (let i = 0; i < n; i++) {
    const t0 = performance.now();
    fn(i);
    tiempos.push(performance.now() - t0);
  }
  const total = performance.now() - inicio;
  tiempos.sort((a, b) => a - b);
  const pct = p => tiempos[Math.max(0, Math.ceil(p * n) - 1)];
  const r = {
    prueba: nombre, n: n,
    promedio_ms: +(tiempos.reduce((s, x) => s + x, 0) / n).toFixed(3),
    p50_ms: +pct(0.50).toFixed(3), p95_ms: +pct(0.95).toFixed(3),
    p99_ms: +pct(0.99).toFixed(3), max_ms: +tiempos[n - 1].toFixed(3),
    ops_por_seg: +(n / (total / 1000)).toFixed(1)
  };
  printjson(r);
  return r;
};

// Mediana de un arreglo numérico.
globalThis.mediana = function (valores) {
  const v = valores.slice().sort((a, b) => a - b);
  const m = Math.floor(v.length / 2);
  return v.length % 2 ? v[m] : (v[m - 1] + v[m]) / 2;
};

globalThis.MB = function (bytes) { return +(bytes / 1048576).toFixed(2); };
