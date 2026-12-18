#!/usr/bin/env bash
# =====================================================================
# pg_latencia.sh — mide tiempo de respuesta (promedio, p50, p95, p99) y
# throughput (tps) de una consulta usando pgbench (incluido en PostgreSQL).
#
# Se ejecuta DENTRO del contenedor de PostgreSQL, por ejemplo desde psql:
#   \! bash /tmp/lab/pg_latencia.sh /tmp/lab/consulta_cliente.pgbench 1 300
# Parámetros: <script.pgbench> <clientes> <transacciones_por_cliente> [base]
# =====================================================================
set -euo pipefail
script=$1; clientes=${2:-1}; trans=${3:-300}; base=${4:-bdventas}
dir=$(mktemp -d); cd "$dir"
salida=$(pgbench -U postgres -n -c "$clientes" -j "$clientes" -t "$trans" -f "$script" -l --log-prefix=lat "$base" 2>&1) || { echo "$salida"; exit 1; }
tps=$(echo "$salida" | awk -F'= ' '/^tps/ {split($2, x, " "); print x[1]}')
# En el log de pgbench la 3.ª columna es la latencia de cada transacción en microsegundos
cat lat.* | awk '{print $3/1000.0}' | sort -g | awk -v tps="$tps" -v c="$clientes" -v s="$(basename "$script")" '
  {a[NR]=$1; suma+=$1}
  function p(q,  i){ i=int(q*NR); if (i<q*NR) i++; if (i<1) i=1; return a[i] }
  END { printf "%-30s clientes=%-2d n=%-5d promedio=%8.3f ms  p50=%8.3f  p95=%8.3f  p99=%8.3f  max=%8.3f ms  throughput=%9.1f tps\n", s, c, NR, suma/NR, p(0.50), p(0.95), p(0.99), a[NR], tps }'
rm -rf "$dir"
