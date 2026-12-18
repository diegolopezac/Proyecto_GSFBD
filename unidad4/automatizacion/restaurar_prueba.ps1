<# =====================================================================
 restaurar_prueba.ps1 — Comprueba que los últimos respaldos se pueden restaurar
 (Laboratorio 4.7, paso 39). Restaura en bases de PRUEBA y compara con el origen:
   PostgreSQL: bdventas -> bdventas_restore     MongoDB: BDventas -> BDventas_restore
 Código de salida: número de restauraciones con problemas (0 = todo válido).
===================================================================== #>
param(
  [string]$PgContenedor    = "practicaPostgres",
  [string]$PgBase          = "bdventas",
  [string]$MongoContenedor = "practicaMongo",
  [string]$MongoBase       = "BDventas",
  [string]$DirRespaldos    = (Join-Path $PSScriptRoot "respaldos")
)
. (Join-Path $PSScriptRoot "credenciales_mongo.ps1")
$fallos = 0

Write-Output "== PostgreSQL"
$dump = Get-ChildItem $DirRespaldos -Filter "${PgBase}_*.dump" | Where-Object Length -gt 0 | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $dump) { Write-Output "No hay respaldos de PostgreSQL"; $fallos++ } else {
  Write-Output "Respaldo: $($dump.FullName)"
  $reloj = [System.Diagnostics.Stopwatch]::StartNew()
  docker cp $dump.FullName "${PgContenedor}:/tmp/restaurar.dump" | Out-Null
  docker exec $PgContenedor psql -U postgres -qc "DROP DATABASE IF EXISTS ${PgBase}_restore WITH (FORCE);" -c "CREATE DATABASE ${PgBase}_restore;"
  docker exec $PgContenedor pg_restore -U postgres -d "${PgBase}_restore" --no-owner /tmp/restaurar.dump
  $r = $LASTEXITCODE
  docker exec $PgContenedor rm -f /tmp/restaurar.dump
  Write-Output ("pg_restore código={0}  duración={1:0.00} s" -f $r, $reloj.Elapsed.TotalSeconds)
  $q = "SELECT count(*) || ' filas, suma importe=' || sum(importe) || ', índices=' || (SELECT count(*) FROM pg_indexes WHERE tablename='ventas') FROM ventas"
  $orig = docker exec $PgContenedor psql -U postgres -d $PgBase -Atc $q
  $rest = docker exec $PgContenedor psql -U postgres -d "${PgBase}_restore" -Atc $q
  Write-Output "Origen    : $orig"; Write-Output "Restaurada: $rest"
  if ($r -eq 0 -and $orig -eq $rest) { Write-Output "RESULTADO: restauración PostgreSQL VÁLIDA" }
  else { Write-Output "RESULTADO: restauración PostgreSQL CON DIFERENCIAS"; $fallos++ }
}

Write-Output ""
Write-Output "== MongoDB"
$arch = Get-ChildItem $DirRespaldos -Filter "${MongoBase}_*.archive.gz" | Where-Object Length -gt 0 | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $arch) { Write-Output "No hay respaldos de MongoDB"; $fallos++ } else {
  Write-Output "Respaldo: $($arch.FullName)"
  $cred = Get-CredencialMongo
  $conf = "/tmp/.mongorestore_$PID.yaml"
  Set-ConfigTemporal $MongoContenedor $conf $cred.Clave
  docker cp $arch.FullName "${MongoContenedor}:/tmp/restaurar.archive.gz" | Out-Null
  $reloj = [System.Diagnostics.Stopwatch]::StartNew()
  docker exec $MongoContenedor mongorestore --quiet --config=$conf -u $cred.Usuario --authenticationDatabase admin --gzip --archive=/tmp/restaurar.archive.gz "--nsFrom=$MongoBase.*" "--nsTo=${MongoBase}_restore.*" --drop
  $r = $LASTEXITCODE
  Write-Output ("mongorestore código={0}  duración={1:0.00} s" -f $r, $reloj.Elapsed.TotalSeconds)
  docker exec $MongoContenedor rm -f /tmp/restaurar.archive.gz $conf
  $js = @"
const r = []; for (const b of ['$MongoBase', '${MongoBase}_restore']) { const d = db.getSiblingDB(b);
  r.push(d.getCollectionNames().filter(n => !n.startsWith('system.')).sort().map(n =>
    n + ':' + d.getCollection(n).countDocuments() + ' docs/' + d.getCollection(n).getIndexes().length + ' índices').join(', ')
    + ' | suma importe Ventas=' + (d.Ventas.aggregate([{ `$group: { _id: null, s: { `$sum: '`$importe' } } }]).toArray()[0] || {}).s); }
print(r[0]); print(r[1]);
"@
  $salida = docker exec $MongoContenedor mongosh --quiet -u $cred.Usuario -p $cred.Clave --authenticationDatabase admin --eval $js
  Write-Output "Origen    : $($salida[0])"; Write-Output "Restaurada: $($salida[1])"
  if ($r -eq 0 -and $salida[0] -eq $salida[1]) { Write-Output "RESULTADO: restauración MongoDB VÁLIDA" }
  else { Write-Output "RESULTADO: restauración MongoDB CON DIFERENCIAS"; $fallos++ }
}
exit $fallos
