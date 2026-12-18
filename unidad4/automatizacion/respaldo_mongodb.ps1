<# =====================================================================
 respaldo_mongodb.ps1 — Respaldo automatizado de BDventas (Laboratorio 4.7)
 Para Windows PowerShell 5.1 o PowerShell 7 con Docker Desktop.
 mongodump (archivo único .archive.gz) dentro del contenedor, verificación con
 mongorestore --dryRun, copia al equipo, retención y registro CSV.
 Credenciales: ver credenciales_mongo.ps1 (variables de entorno o archivo DPAPI).
 Uso:   powershell -ExecutionPolicy Bypass -File .\respaldo_mongodb.ps1
===================================================================== #>
param(
  [string]$Contenedor   = "practicaMongo",
  [string]$Base         = "BDventas",
  [string]$DirRespaldos = (Join-Path $PSScriptRoot "respaldos"),
  [int]$RetencionDias   = 7
)
. (Join-Path $PSScriptRoot "credenciales_mongo.ps1")
$cred = Get-CredencialMongo
New-Item -ItemType Directory -Force -Path $DirRespaldos | Out-Null
$registro = Join-Path $DirRespaldos "registro_respaldos.csv"
$alertas  = Join-Path $DirRespaldos "alertas.log"
if (-not (Test-Path $registro)) {
  "fecha_inicio,motor,base,archivo,tamano_bytes,duracion_s,codigo_salida,sha256,estado" | Set-Content -Path $registro -Encoding UTF8
}
$inicio  = Get-Date
$archivo = "{0}_{1:yyyyMMdd_HHmmss}.archive.gz" -f $Base, $inicio
$destino = Join-Path $DirRespaldos $archivo
$tmp     = "/tmp/$archivo"
$conf    = "/tmp/.mongodump_$PID.yaml"
$reloj   = [System.Diagnostics.Stopwatch]::StartNew()

Set-ConfigTemporal $Contenedor $conf $cred.Clave
docker exec $Contenedor mongodump --quiet --config=$conf -u $cred.Usuario --authenticationDatabase admin --db $Base --gzip --archive=$tmp
$codigo = $LASTEXITCODE
if ($codigo -eq 0) {
  docker exec $Contenedor mongorestore --quiet --config=$conf -u $cred.Usuario --authenticationDatabase admin --gzip --archive=$tmp --dryRun | Out-Null
  if ($LASTEXITCODE -ne 0) { $codigo = 90 }
}
if ($codigo -eq 0) { docker cp "${Contenedor}:$tmp" $destino | Out-Null; $codigo = $LASTEXITCODE }
docker exec $Contenedor rm -f $tmp $conf 2>$null | Out-Null
$reloj.Stop()

$tam  = if (Test-Path $destino) { (Get-Item $destino).Length } else { 0 }
$hash = if (Test-Path $destino) { (Get-FileHash $destino -Algorithm SHA256).Hash.Substring(0, 16).ToLower() } else { "-" }
$estado = if ($codigo -eq 0) { "OK" } else { "FALLO" }
$dur = $reloj.Elapsed.TotalSeconds.ToString("0.00", [Globalization.CultureInfo]::InvariantCulture)
"{0:yyyy-MM-dd HH:mm:ss},mongodb,{1},{2},{3},{4},{5},{6},{7}" -f $inicio, $Base, $destino, $tam, $dur, $codigo, $hash, $estado |
  Add-Content -Path $registro -Encoding UTF8
if ($codigo -eq 0) {
  Get-ChildItem $DirRespaldos -Filter "${Base}_*.archive.gz" |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetencionDias) } |
    ForEach-Object { Write-Output "Eliminado por retención: $($_.FullName)"; Remove-Item $_.FullName }
}
Write-Output ("[{0:yyyy-MM-dd HH:mm:ss}] MongoDB {1} -> {2}  tamaño={3} B  duración={4}s  código={5}  estado={6}" -f $inicio, $Base, $destino, $tam, $dur, $codigo, $estado)
if ($codigo -ne 0) {
  $msg = "[{0:yyyy-MM-dd HH:mm:ss}] ALERTA crítica: falló el respaldo de MongoDB {1} (código {2})" -f $inicio, $Base, $codigo
  Add-Content -Path $alertas -Value $msg -Encoding UTF8
  Write-Warning $msg
}
exit $codigo
