<# =====================================================================
 respaldo_postgresql.ps1 — Respaldo automatizado de bdventas (Laboratorio 4.7)
 Para Windows PowerShell 5.1 o PowerShell 7 con Docker Desktop.
 Ejecuta pg_dump dentro del contenedor, verifica el archivo con pg_restore --list,
 lo copia a la carpeta de respaldos, aplica retención y registra en un CSV:
 fecha, duración, código de salida, tamaño, ubicación y hash.

 Uso:   powershell -ExecutionPolicy Bypass -File .\respaldo_postgresql.ps1
 Parámetros opcionales: -Contenedor practicaPostgres -Base bdventas -DirRespaldos C:\respaldos -RetencionDias 7
 No requiere contraseña: dentro del contenedor el usuario postgres se conecta por socket local.
===================================================================== #>
param(
  [string]$Contenedor   = "practicaPostgres",
  [string]$Base         = "bdventas",
  [string]$Usuario      = "postgres",
  [string]$DirRespaldos = (Join-Path $PSScriptRoot "respaldos"),
  [int]$RetencionDias   = 7
)
New-Item -ItemType Directory -Force -Path $DirRespaldos | Out-Null
$registro = Join-Path $DirRespaldos "registro_respaldos.csv"
$alertas  = Join-Path $DirRespaldos "alertas.log"
if (-not (Test-Path $registro)) {
  "fecha_inicio,motor,base,archivo,tamano_bytes,duracion_s,codigo_salida,sha256,estado" | Set-Content -Path $registro -Encoding UTF8
}
$inicio  = Get-Date
$archivo = "{0}_{1:yyyyMMdd_HHmmss}.dump" -f $Base, $inicio
$destino = Join-Path $DirRespaldos $archivo
$tmp     = "/tmp/$archivo"
$reloj   = [System.Diagnostics.Stopwatch]::StartNew()

# 1) Respaldo en formato personalizado (-Fc) dentro del contenedor
docker exec $Contenedor pg_dump -U $Usuario -Fc -d $Base -f $tmp
$codigo = $LASTEXITCODE
# 2) Verificación: pg_restore debe poder leer el índice (TOC) del respaldo
if ($codigo -eq 0) {
  docker exec $Contenedor pg_restore --list $tmp | Out-Null
  if ($LASTEXITCODE -ne 0) { $codigo = 90 }
}
# 3) Copia al equipo y limpieza del temporal
if ($codigo -eq 0) { docker cp "${Contenedor}:$tmp" $destino | Out-Null; $codigo = $LASTEXITCODE }
docker exec $Contenedor rm -f $tmp 2>$null | Out-Null
$reloj.Stop()

$tam  = if (Test-Path $destino) { (Get-Item $destino).Length } else { 0 }
$hash = if (Test-Path $destino) { (Get-FileHash $destino -Algorithm SHA256).Hash.Substring(0, 16).ToLower() } else { "-" }
$estado = if ($codigo -eq 0) { "OK" } else { "FALLO" }
$dur = $reloj.Elapsed.TotalSeconds.ToString("0.00", [Globalization.CultureInfo]::InvariantCulture)
"{0:yyyy-MM-dd HH:mm:ss},postgresql,{1},{2},{3},{4},{5},{6},{7}" -f $inicio, $Base, $destino, $tam, $dur, $codigo, $hash, $estado |
  Add-Content -Path $registro -Encoding UTF8

# 4) Retención: solo si este respaldo fue exitoso
if ($codigo -eq 0) {
  Get-ChildItem $DirRespaldos -Filter "${Base}_*.dump" |
    Where-Object { $_.LastWriteTime -lt (Get-Date).AddDays(-$RetencionDias) } |
    ForEach-Object { Write-Output "Eliminado por retención: $($_.FullName)"; Remove-Item $_.FullName }
}
Write-Output ("[{0:yyyy-MM-dd HH:mm:ss}] PostgreSQL {1} -> {2}  tamaño={3} B  duración={4}s  código={5}  estado={6}" -f $inicio, $Base, $destino, $tam, $dur, $codigo, $estado)
if ($codigo -ne 0) {
  $msg = "[{0:yyyy-MM-dd HH:mm:ss}] ALERTA crítica: falló el respaldo de PostgreSQL {1} (código {2})" -f $inicio, $Base, $codigo
  Add-Content -Path $alertas -Value $msg -Encoding UTF8
  Write-Warning $msg
}
exit $codigo
