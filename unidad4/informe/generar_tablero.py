"""
generar_tablero.py — Maqueta del tablero de monitoreo (Laboratorio 4.6, paso 32).
Usa las métricas medidas en los laboratorios (carpeta ../evidencias) y genera
tablero_monitoreo.png.   Requiere: pip install matplotlib
"""
import csv
from pathlib import Path
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.patches import FancyBboxPatch

BASE = Path(__file__).resolve().parent
EVID = BASE.parent / "evidencias"

# Paleta de referencia (modo claro): tintas, superficie, series y estados
INK, INK2, GRID, AXIS, SURF, PLANE = "#191919", "#666666", "#e7e7e7", "#c2c2c2", "#ffffff", "#f9f9f9"
S1, S2 = "#257de0", "#f47230"            # serie 1 = mitigado (azul), serie 2 = incidente (naranja)
GOOD, WARN, CRIT = "#0aac23", "#fbb315", "#dc3c3d"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 9})

def serie(archivo, fase):
    with open(EVID / archivo, newline="") as f:
        filas = [r for r in csv.reader(f)][1:]
    xs = [float(r[1]) for r in filas if r[0] == fase]
    ys = [float(r[2]) for r in filas if r[0] == fase]
    return xs, ys

# label, valor principal, línea secundaria, (estado, color, icono)
TILES = [
    ("Disponibilidad", "2 de 2 en línea", "pg_isready OK · ping MongoDB = 1", ("OK", GOOD, "●")),
    ("Latencia p95 del reporte", "8.0 | 15.2 ms", "Incidente: 67.9 | 61.3 ms · umbral 50 ms", ("OK tras mitigar", GOOD, "●")),
    ("Throughput del reporte", "3,786 | 867 /s", "Incidente: 292 | 166 consultas por s", ("OK", GOOD, "●")),
    ("CPU del contenedor (4 vCPU)", "394 % | 400 %", "Bajo carga de 16 | 8 clientes", ("Saturada", WARN, "▲")),
    ("Consultas lentas (> 50 ms)", "0 | 0", "Incidente: 2,603 en 20 s | 181 en 15 s", ("OK tras mitigar", GOOD, "●")),
    ("Conexiones en uso", "17 % | 0.05 %", "17 de 100 (carga) | 4 de 8,000 (reposo)", ("OK · umbral 80 %", GOOD, "●")),
    ("Caché", "100 % | 0.8 %", "aciertos PostgreSQL | uso WiredTiger", ("OK · umbral 95 %", GOOD, "●")),
    ("Tamaño de las bases", "16 MB | 8.8 MB", "bdventas | BDventas (datos + índices)", ("Informativo", INK2, "○")),
    ("Deadlocks acumulados", "1", "Provocado en el laboratorio 4.5", ("Revisar", WARN, "▲")),
    ("Respaldos y disco", "OK · 22 % libre", "Último respaldo OK; 1 fallo simulado", ("Alerta R1 probada", CRIT, "■")),
]

fig = plt.figure(figsize=(13, 8.6), dpi=170, facecolor=PLANE)
fig.text(0.03, 0.962, "Tablero de monitoreo · BDventas (PostgreSQL 17 | MongoDB 8.0)", fontsize=16, weight="bold", color=INK)
fig.text(0.03, 0.933, "Maqueta con métricas medidas el 17-dic-2026 en el entorno Docker del laboratorio. "
         "En cada indicador doble, el primer valor es PostgreSQL y el segundo MongoDB.", fontsize=9.5, color=INK2)

cols, rows = 5, 2
tw, th, gx, gy, x0, ytop = 0.178, 0.18, 0.0155, 0.022, 0.03, 0.9
for i, (lab, val, sub, (est, col, ico)) in enumerate(TILES):
    r, c = divmod(i, cols)
    x, y = x0 + c * (tw + gx), ytop - (r + 1) * th - r * gy
    fig.patches.append(FancyBboxPatch((x, y), tw, th, boxstyle="round,pad=0,rounding_size=0.008",
                       transform=fig.transFigure, facecolor=SURF, edgecolor="#e2e2e2", linewidth=0.8))
    fig.text(x + 0.012, y + th - 0.032, lab, fontsize=9.5, color=INK2)
    fig.text(x + 0.012, y + th - 0.082, val, fontsize=15, weight="bold", color=INK)
    fig.text(x + 0.012, y + th - 0.115, sub, fontsize=7.4, color=INK2)
    fig.text(x + 0.012, y + 0.018, ico, fontsize=10, color=col)
    fig.text(x + 0.030, y + 0.018, est, fontsize=8.5, color=INK)

def grafica(pos, archivo, titulo, subtitulo, unidad, etq_inc, etq_mit):
    ax = fig.add_axes(pos, facecolor=SURF)
    for fase, color, etq in (("incidente", S2, etq_inc), ("mitigado", S1, etq_mit)):
        xs, ys = serie(archivo, fase)
        ax.plot(xs, ys, color=color, linewidth=2, marker="o", markersize=4.5,
                markeredgecolor=SURF, markeredgewidth=1.2, solid_capstyle="round")
        ax.annotate(f"{etq} {ys[-1]:,.0f}", xy=(xs[-1], ys[-1]), xytext=(8, 0), textcoords="offset points",
                    va="center", fontsize=8.5, color=INK, annotation_clip=False)
    ax.set_title(titulo, loc="left", fontsize=10.5, color=INK, pad=22)
    ax.text(0, 1.035, subtitulo, transform=ax.transAxes, fontsize=8.2, color=INK2)
    ax.set_ylabel(unidad, color=INK2, fontsize=8.5)
    ax.set_xlabel("segundos de la prueba de carga", color=INK2, fontsize=8.5)
    ax.set_ylim(bottom=0)
    ax.set_xticks(xs)
    ax.grid(axis="y", color=GRID, linewidth=0.8); ax.set_axisbelow(True)
    for s in ("top", "right", "left"): ax.spines[s].set_visible(False)
    ax.spines["bottom"].set_color(AXIS)
    ax.tick_params(colors=INK2, labelsize=8, length=0)
    ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:,.0f}"))

ybot = 0.085
grafica([0.065, ybot, 0.33, 0.335], "pg_carga_progreso.csv",
        "PostgreSQL · transacciones por segundo (16 clientes)",
        "Incidente: filtro con to_char() · Mitigado: rango de fechas + idx_ventas_fecha",
        "transacciones por s", "Incidente", "Mitigado")
grafica([0.555, ybot, 0.33, 0.335], "mongo_carga_progreso.csv",
        "MongoDB · consultas por segundo (8 clientes)",
        "Incidente: \\$expr + \\$dateToString · Mitigado: rango de fechas + índice fecha_venta",
        "consultas por s", "Incidente", "Mitigado")
fig.text(0.03, 0.018, "Fuentes: pg_stat_database, pg_stat_activity, pg_stat_statements, log del servidor, pgbench; "
         "serverStatus, currentOp, system.profile, dbStats; docker stats; registro_respaldos.csv.",
         fontsize=7.8, color=INK2)
fig.savefig(BASE / "tablero_monitoreo.png", facecolor=PLANE)
print("Generado:", BASE / "tablero_monitoreo.png")
