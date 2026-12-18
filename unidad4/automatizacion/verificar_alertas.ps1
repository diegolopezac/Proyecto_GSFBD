<# =====================================================================
 verificar_alertas.ps1 — Alertas de respaldo y espacio libre (Laboratorio 4.7, paso 40)
   R1 último respaldo de un motor con código distinto de 0          (crítica)
   R2 último respaldo exitoso con más de MaxHoras horas (26)          (alta)
   R3 respaldo nuevo < 50 % del tamaño del anterior                   (media)
   R4 espacio libre en la unidad de respaldos < MinLibrePct % (15)    (crítica)
 Escribe en alertas.log; con -Notificar muestra además un aviso emergente de Windows.
 Código de salida = número de alertas.
===================================================================== #>
param(
  [string]$DirRespaldos = (Join-Path $PSScriptRoot "respaldos"),
  [int]$MaxHoras = 26,
  [int]$MinLibrePct = 15,
  [switch]$Notificar
)
$registro = Join-Path $DirRespaldos "registro_respaldos.csv"
$alertasLog = Join-Path $DirRespaldos "alertas.log"
$ahora = Get-Date; $n = 0
function Alerta([string]$texto) {
  $script:n++
  $linea = "[{0:yyyy-MM-dd HH:mm:ss}] ALERTA {1}" -f $ahora, $texto
  Write-Output $linea; Add-Content -Path $alertasLog -Value $linea -Encoding UTF8
  if ($Notificar -and $IsWindows -ne $false) {   # $IsWindows no existe en 5.1 (=$null) y es $true en Windows con PS 7
    msg.exe $env:USERNAME "BDventas: $texto" 2>$null
  }
}
function Ok([string]$texto) { Write-Output ("[{0:yyyy-MM-dd HH:mm:ss}] OK     {1}" -f $ahora, $texto) }

if (-not (Test-Path $registro)) { Alerta "(crítica) no existe el registro de respaldos $registro"; exit $n }
$filas = Import-Csv $registro
foreach ($motor in "postgresql", "mongodb") {
  $delMotor = @($filas | Where-Object motor -eq $motor)
  if ($delMotor.Count -eq 0) { Alerta "(crítica) R1 ${motor}: no hay respaldos registrados"; continue }
  $ultimo = $delMotor[-1]
  if ($ultimo.codigo_salida -ne "0") { Alerta "(crítica) R1 ${motor}: el último respaldo falló con código $($ultimo.codigo_salida)" }
  else { Ok "R1 ${motor}: último respaldo con código 0" }
  $exitos = @($delMotor | Where-Object codigo_salida -eq "0")
  if ($exitos.Count -eq 0) { Alerta "(alta) R2 ${motor}: no hay ningún respaldo exitoso"; continue }
  $fecha = [datetime]::ParseExact($exitos[-1].fecha_inicio, "yyyy-MM-dd HH:mm:ss", $null)
  $horas = [math]::Floor(($ahora - $fecha).TotalHours)
  if ($horas -gt $MaxHoras) { Alerta "(alta) R2 ${motor}: último respaldo exitoso hace $horas h (> $MaxHoras h)" }
  else { Ok "R2 ${motor}: último respaldo exitoso hace $horas h" }
  if ($exitos.Count -ge 2) {
    $ant = [int64]$exitos[-2].tamano_bytes; $nue = [int64]$exitos[-1].tamano_bytes
    if ($nue -lt $ant / 2) { Alerta "(media) R3 ${motor}: el respaldo bajó de $ant a $nue bytes" }
    else { Ok "R3 ${motor}: tamaño estable ($ant -> $nue bytes)" }
  }
}
$ruta = (Resolve-Path $DirRespaldos).Path
$unidad = [System.IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $ruta.StartsWith($_.RootDirectory.FullName) } |
  Sort-Object { $_.RootDirectory.FullName.Length } -Descending | Select-Object -First 1
$libre = [math]::Floor(100 * $unidad.AvailableFreeSpace / $unidad.TotalSize)
if ($libre -lt $MinLibrePct) { Alerta "(crítica) R4 espacio libre en $($unidad.Name): $libre % (< $MinLibrePct %)" }
else { Ok "R4 espacio libre en $($unidad.Name): $libre %" }
exit $n
