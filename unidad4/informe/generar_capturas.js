// =====================================================================
// generar_capturas.js — Dibuja las capturas del informe a partir de las
// salidas reales guardadas en ../evidencias (texto literal, sin editar).
//
// Cada captura muestra el comando con que se ejecutó el script y un extracto
// de su salida: las líneas se copian tal cual del archivo de evidencia; "[…]"
// marca las líneas omitidas. El usuario y la contraseña de MongoDB se muestran
// enmascarados (<usuario>, <clave>). Las horas de las salidas están en UTC.
//
// Uso:  node generar_capturas.js        (requiere Playwright con Chromium;
//       si hay python3 con Pillow, reduce los PNG a 64 colores)
// Salida: capturas/captura_<id>.png y capturas/manifiesto.json (índice auxiliar;
//         no se sube al repositorio porque repite las leyendas del informe)
// =====================================================================
const fs = require("fs");
const path = require("path");
const { chromium } = require("playwright");

const EVID = path.join(__dirname, "..", "evidencias");
const SALIDA = path.join(__dirname, "capturas");
const COLS_MAX = 96;  // columnas de la "terminal": el texto más largo se parte como en una consola real
const COLS_MIN = 60;

const pg = (script, archivo) =>
  `docker exec practicaPostgres psql -U postgres -d bdventas -f /tmp/lab/${script} 2>&1 | tee evidencias/${archivo}`;
const mongo = (script, archivo) =>
  `docker exec practicaMongo mongosh --quiet -u <usuario> -p <clave> --authenticationDatabase admin /tmp/lab/${script} 2>&1 | tee evidencias/${archivo}`;
const PG = "Terminal · PostgreSQL 17.12 (contenedor practicaPostgres)";
const MG = "Terminal · MongoDB 8.0.40 (contenedor practicaMongo)";

// id, título de la ventana, leyenda para el informe y paneles:
// { archivo, rangos [[desde, hasta], ...] (líneas del archivo), comando?, subtitulo?, prefijo? }
const CAPTURAS = [
  { id: "3-a", ventana: PG, leyenda: "psql: carga de las 50,000 ventas, total de registros y ventas por ciudad.",
    paneles: [{ archivo: "pg_01_crea_BDventas.txt", rangos: [[22, 23], [34, 49]],
      comando: "docker exec practicaPostgres psql -U postgres -f /tmp/01_crea_BDventas.sql 2>&1 | tee unidad4/evidencias/pg_01_crea_BDventas.txt" }] },
  { id: "3-b", ventana: MG, leyenda: "mongosh: script crea_BDventas.js del docente, tiempo de carga, show collections y countDocuments().",
    paneles: [
      { archivo: "mongo_01_crea_BDventas.txt", rangos: [[2, 2], [45, 47]],
        comando: "time docker exec practicaMongo mongosh --quiet -u <usuario> -p <clave> --authenticationDatabase admin /tmp/crea_BDventas.js" },
      { archivo: "mongo_01_crea_BDventas.txt", rangos: [[48, 49], [76, 76]], subtitulo: "Verificación posterior con mongosh --eval (añadida al mismo archivo)" }] },

  { id: "4.1-a", ventana: PG, leyenda: "EXPLAIN (ANALYZE, BUFFERS) de la consulta por cliente: Seq Scan que descarta 49,978 filas.",
    paneles: [{ archivo: "pg_lab4_1_diagnostico.txt", rangos: [[32, 45]], comando: pg("lab4_1_diagnostico.sql", "pg_lab4_1_diagnostico.txt") }] },
  { id: "4.1-b", ventana: MG, leyenda: "explain(\"executionStats\") de la misma consulta: COLLSCAN con 50,000 documentos examinados.",
    paneles: [{ archivo: "mongo_lab4_1_diagnostico.txt", rangos: [[24, 33]], comando: mongo("lab4_1_diagnostico.js", "mongo_lab4_1_diagnostico.txt") }] },
  { id: "4.1-c", ventana: PG, leyenda: "pg_stat_activity, conexiones en uso y tamaño de la base y de la tabla.",
    paneles: [{ archivo: "pg_lab4_1_diagnostico.txt", rangos: [[75, 100]], comando: pg("lab4_1_diagnostico.sql", "pg_lab4_1_diagnostico.txt") }] },
  { id: "4.1-d", ventana: MG, leyenda: "serverStatus(): conexiones, memoria y caché de WiredTiger.",
    paneles: [{ archivo: "mongo_lab4_1_diagnostico.txt", rangos: [[63, 70], [82, 100]], comando: mongo("lab4_1_diagnostico.js", "mongo_lab4_1_diagnostico.txt") }] },

  { id: "4.2-a", ventana: PG, leyenda: "Filtro con EXTRACT sobre la columna: Seq Scan y estimación de 1 fila (hay 2,219).",
    paneles: [{ archivo: "pg_lab4_2_optimizacion.txt", rangos: [[10, 23]], comando: pg("lab4_2_optimizacion.sql", "pg_lab4_2_optimizacion.txt") }] },
  { id: "4.2-b", ventana: PG, leyenda: "Filtro por rango con índice en fecha_venta: Bitmap Index Scan y, con el índice de cobertura, Index Only Scan.",
    paneles: [{ archivo: "pg_lab4_2_optimizacion.txt", rangos: [[48, 50], [66, 79], [94, 96], [99, 109]], comando: pg("lab4_2_optimizacion.sql", "pg_lab4_2_optimizacion.txt") }] },
  { id: "4.2-c", ventana: MG, leyenda: "MongoDB: COLLSCAN con $year/$month, IXSCAN con el rango y PROJECTION_COVERED con el índice de cobertura.",
    paneles: [{ archivo: "mongo_lab4_2_optimizacion.txt", rangos: [[5, 13], [48, 64], [86, 94]], comando: mongo("lab4_2_optimizacion.js", "mongo_lab4_2_optimizacion.txt") }] },

  { id: "4.3-a", ventana: PG, leyenda: "Consulta por cliente antes (Seq Scan) y después del índice idx_ventas_cliente (Bitmap Index Scan).",
    paneles: [{ archivo: "pg_lab4_3_indices.txt", rangos: [[6, 6], [13, 23], [55, 69]], comando: pg("lab4_3_indices.sql", "pg_lab4_3_indices.txt") }] },
  { id: "4.3-b", ventana: MG, leyenda: "Consulta por cliente antes (COLLSCAN) y después de crear idcliente_1 y el índice compuesto (IXSCAN).",
    paneles: [{ archivo: "mongo_lab4_3_indices.txt", rangos: [[2, 13], [58, 73]], comando: mongo("lab4_3_indices.js", "mongo_lab4_3_indices.txt") }] },
  { id: "4.3-c", ventana: "Terminal · PostgreSQL 17.12 y MongoDB 8.0.40", leyenda: "Costo de inserción (mediana de 5 lotes de 10,000) con 1, 3 y 5 índices.",
    paneles: [
      { archivo: "pg_lab4_3_indices.txt", rangos: [[41, 45], [88, 102]], comando: pg("lab4_3_indices.sql", "pg_lab4_3_indices.txt") },
      { archivo: "mongo_lab4_3_indices.txt", rangos: [[43, 48], [103, 108], [117, 121]], comando: mongo("lab4_3_indices.js", "mongo_lab4_3_indices.txt") }] },
  { id: "4.3-d", ventana: "Terminal · PostgreSQL 17.12 y MongoDB 8.0.40", leyenda: "Uso real de cada índice: pg_stat_user_indexes (idx_scan) y $indexStats.",
    paneles: [
      { archivo: "pg_lab4_3_indices.txt", rangos: [[195, 206]], comando: pg("lab4_3_indices.sql", "pg_lab4_3_indices.txt") },
      { archivo: "mongo_lab4_3_indices.txt", rangos: [[210, 232]], comando: mongo("lab4_3_indices.js", "mongo_lab4_3_indices.txt") }] },

  { id: "4.4-a", ventana: MG, leyenda: "Índice compuesto {estado: 1, fecha_venta: -1}: LIMIT ← FETCH ← IXSCAN frente a SORT ← COLLSCAN.",
    paneles: [{ archivo: "mongo_lab4_4_agregaciones_diseno.txt", rangos: [[2, 22]], comando: mongo("lab4_4_agregaciones_diseno.js", "mongo_lab4_4_agregaciones_diseno.txt") }] },
  { id: "4.4-b", ventana: MG, leyenda: "Pipeline de ventas pagadas por cliente (primeros resultados) y su plan.",
    paneles: [{ archivo: "mongo_lab4_4_agregaciones_diseno.txt", rangos: [[70, 86], [121, 132]], comando: mongo("lab4_4_agregaciones_diseno.js", "mongo_lab4_4_agregaciones_diseno.txt") }] },
  { id: "4.4-c", ventana: MG, leyenda: "Índice único sobre Clientes.correo: el duplicado se rechaza con E11000.",
    paneles: [{ archivo: "mongo_lab4_4_agregaciones_diseno.txt", rangos: [[177, 180]], comando: mongo("lab4_4_agregaciones_diseno.js", "mongo_lab4_4_agregaciones_diseno.txt") }] },

  { id: "4.5-a", ventana: "Terminal · PostgreSQL 17.12 · tres sesiones psql simultáneas",
    leyenda: "Bloqueo de fila: la sesión B espera 4 s a que A confirme; el monitor la ve en pg_stat_activity y pg_locks. Cada sesión va en su panel (en el archivo, sus líneas llevan el prefijo [Sesión A] o [Sesión B]); horas en UTC.",
    paneles: [
      { archivo: "pg_lab4_5_concurrencia.txt", rangos: [[10, 11]], comando: "bash postgresql/lab4_5_concurrencia_demo.sh > evidencias/pg_lab4_5_concurrencia.txt 2>&1" },
      { archivo: "pg_lab4_5_concurrencia.txt", rangos: [[27, 35], [40, 46]], subtitulo: "Sesión A", prefijo: "[Sesión A] ", columna: true },
      { archivo: "pg_lab4_5_concurrencia.txt", rangos: [[48, 59]], subtitulo: "Sesión B", prefijo: "[Sesión B] ", columna: true },
      { archivo: "pg_lab4_5_concurrencia.txt", rangos: [[12, 24]], subtitulo: "Monitor" }] },
  { id: "4.5-b", ventana: PG, leyenda: "Deadlock: PostgreSQL lo detecta y aborta la transacción de A; B termina. Contador y registro del servidor (UTC).",
    paneles: [{ archivo: "pg_lab4_5_concurrencia.txt", rangos: [[114, 130], [146, 152]], comando: "bash postgresql/lab4_5_concurrencia_demo.sh > evidencias/pg_lab4_5_concurrencia.txt 2>&1" }] },
  { id: "4.5-c", ventana: MG, leyenda: "Dos clientes de mongosh con 2,000 incrementos cada uno: $inc, leer-modificar-escribir y control optimista.",
    paneles: [{ archivo: "mongo_lab4_5_concurrencia.txt", rangos: [[2, 18]], comando: "bash mongodb/lab4_5_concurrencia_demo.sh > evidencias/mongo_lab4_5_concurrencia.txt 2>&1" }] },

  { id: "4.6-a", ventana: PG, leyenda: "Incidente: 13 sesiones con la misma consulta y pg_stat_statements con la consulta culpable.",
    paneles: [{ archivo: "pg_lab4_6_incidente.txt", rangos: [[10, 20], [39, 46]], comando: "bash postgresql/lab4_6_incidente_demo.sh > evidencias/pg_lab4_6_incidente.txt 2>&1" }] },
  { id: "4.6-b", ventana: MG, leyenda: "Perfilador de MongoDB (umbral 50 ms): 181 operaciones lentas con COLLSCAN y su explain.",
    paneles: [{ archivo: "mongo_lab4_6_incidente.txt", rangos: [[1, 7], [59, 72], [109, 122]], comando: "bash mongodb/lab4_6_incidente_demo.sh > evidencias/mongo_lab4_6_incidente.txt 2>&1" }] },
  { id: "4.6-c", ventana: PG, leyenda: "pgbench con la misma carga antes (292 tps, p95 67.9 ms) y después de mitigar (3,786 tps, p95 8.0 ms).",
    paneles: [{ archivo: "pg_lab4_6_incidente.txt", rangos: [[10, 10], [30, 37], [101, 101], [122, 128]], comando: "bash postgresql/lab4_6_incidente_demo.sh > evidencias/pg_lab4_6_incidente.txt 2>&1" }] },

  { id: "4.7-a", ventana: "Terminal · automatización de respaldos (Bash)", leyenda: "Respaldo de ambos motores y registro en registro_respaldos.csv (horas en UTC).",
    paneles: [{ archivo: "automatizacion_respaldo_restauracion.txt", rangos: [[1, 5], [54, 60]] }] },
  { id: "4.7-b", ventana: "Terminal · automatización de respaldos (Bash)", leyenda: "Restauración de prueba en bdventas_restore y BDventas_restore, comparada con el origen.",
    paneles: [{ archivo: "automatizacion_respaldo_restauracion.txt", rangos: [[7, 21]] }] },
  { id: "4.7-c", ventana: "Terminal · automatización de respaldos (Bash)", leyenda: "Programación con cron (demostración cada minuto, retirada al terminar) y su registro (horas en UTC).",
    paneles: [{ archivo: "automatizacion_respaldo_restauracion.txt", rangos: [[45, 52]] }] },
];

const esc = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
const largo = (s) => s.replace(/\t/g, "    ").length;

function lineasPanel(p) {
  const todas = fs.readFileSync(path.join(EVID, p.archivo), "utf8").split("\n");
  const salida = [];
  p.rangos.forEach(([a, b], i) => {
    if (i > 0) salida.push({ omitido: true });
    for (let n = a; n <= b; n++) {
      let t = (todas[n - 1] ?? "").replace(/\s+$/, "");
      if (p.prefijo) {
        if (!t.startsWith(p.prefijo)) throw new Error(`${p.archivo}:${n} no empieza con ${p.prefijo}`);
        t = t.slice(p.prefijo.length);
      }
      salida.push({ texto: t });
    }
  });
  return salida;
}

function html(c) {
  let cols = COLS_MIN;
  const paneles = c.paneles.map((p) => {
    const ls = lineasPanel(p);
    ls.forEach((l) => { if (l.texto) cols = Math.max(cols, largo(l.texto)); });
    if (p.comando) cols = Math.max(cols, largo(p.comando) + 2);
    return { ...p, ls };
  });
  cols = Math.min(cols, COLS_MAX);
  const bloque = (p, ancho) => {
    const sub = p.subtitulo ? `<div class="sub">${esc(p.subtitulo)}</div>` : "";
    const cmd = p.comando ? `<span class="prompt">$</span> <span class="cmd">${esc(p.comando)}</span>\n` : "";
    const txt = p.ls.map((l) => l.omitido ? `<span class="omit">[…]</span>` : esc(l.texto)).join("\n");
    return `${sub}<pre style="width:${ancho}ch">${cmd}${txt}</pre>`;
  };
  // Los paneles marcados con columna:true y consecutivos van lado a lado (como ventanas separadas)
  const grupos = [];
  paneles.forEach((p) => {
    const ult = grupos[grupos.length - 1];
    if (p.columna && ult && ult.columna) ult.items.push(p); else grupos.push({ columna: !!p.columna, items: [p] });
  });
  const cuerpo = grupos.map((g) => {
    if (g.items.length === 1) return bloque(g.items[0], cols);
    const ancho = Math.floor((cols - 2 * (g.items.length - 1)) / g.items.length);
    return `<div class="fila">${g.items.map((p) => `<div class="col">${bloque(p, ancho)}</div>`).join("")}</div>`;
  }).join("");
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><style>
    body { margin: 0; padding: 12px; background: #ffffff; }
    .ventana { display: inline-block; background: #1e1e1e; border: 1px solid #3c3c3c; border-radius: 8px; overflow: hidden;
               font-family: "JetBrains Mono", "DejaVu Sans Mono", monospace; font-size: 13px; }
    .barra { background: #2d2d2d; color: #cccccc; padding: 7px 12px; font-family: "DejaVu Sans", sans-serif; font-size: 12px;
             display: flex; align-items: center; gap: 7px; border-bottom: 1px solid #3c3c3c; }
    .punto { width: 11px; height: 11px; border-radius: 50%; background: #5a5a5a; display: inline-block; }
    .titulo { margin-left: 8px; }
    .sub { background: #252526; color: #9cdcfe; padding: 4px 14px; font-size: 12px; border-top: 1px solid #3c3c3c; }
    .fila { display: flex; } .col + .col { border-left: 1px solid #3c3c3c; }
    pre { margin: 0; padding: 9px 14px 11px; color: #d4d4d4; line-height: 1.38;
          font-variant-ligatures: none; font-feature-settings: "liga" 0, "calt" 0;
          white-space: pre-wrap; word-break: break-all; tab-size: 4; font-family: inherit; }
    .prompt { color: #6a9955; font-weight: bold; } .cmd { color: #ffffff; } .omit { color: #808080; }
  </style></head><body><div class="ventana" id="v"><div class="barra"><span class="punto"></span><span class="punto"></span>
  <span class="punto"></span><span class="titulo">${esc(c.ventana)}</span></div>${cuerpo}</div></body></html>`;
}

(async () => {
  fs.mkdirSync(SALIDA, { recursive: true });
  const navegador = await chromium.launch();
  const pagina = await navegador.newPage({ deviceScaleFactor: 2, viewport: { width: 1200, height: 800 } });
  const manifiesto = [];
  for (const c of CAPTURAS) {
    await pagina.setContent(html(c));
    await pagina.evaluate(() => document.fonts.ready);
    const v = await pagina.$("#v");
    const caja = await v.boundingBox();
    const archivo = `captura_${c.id.replace(/[.-]/g, "_")}.png`;
    await v.screenshot({ path: path.join(SALIDA, archivo) });
    const fuentes = c.paneles.map((p) => `${p.archivo} (líneas ${p.rangos.map(([a, b]) => a === b ? a : `${a}–${b}`).join(", ")})`);
    manifiesto.push({ id: c.id, archivo, ancho: Math.round(caja.width), alto: Math.round(caja.height), leyenda: c.leyenda,
      fuentes: [...new Set(fuentes)] });
    console.log(`${archivo}  ${Math.round(caja.width)}×${Math.round(caja.height)} px`);
  }
  await navegador.close();
  fs.writeFileSync(path.join(SALIDA, "manifiesto.json"), JSON.stringify(manifiesto, null, 2) + "\n");

  // Opcional: reduce cada PNG a 64 colores (texto sobre fondo liso; no se nota y pesa ~4 veces menos).
  const reducir = `import sys, glob
from PIL import Image
for f in glob.glob(sys.argv[1] + "/captura_*.png"):
    Image.open(f).convert("RGB").quantize(colors=64, method=Image.Quantize.FASTOCTREE, dither=Image.Dither.NONE).save(f, optimize=True)`;
  const r = require("child_process").spawnSync("python3", ["-c", reducir, SALIDA], { stdio: "inherit" });
  console.log(r.status === 0 ? "PNG reducidos a 64 colores" : "Aviso: no se redujeron los PNG (falta python3 con Pillow)");
})();
