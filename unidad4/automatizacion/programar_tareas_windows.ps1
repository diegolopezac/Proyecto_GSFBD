<# =====================================================================
 programar_tareas_windows.ps1 — Programa los respaldos en el Programador de tareas
 de Windows (Laboratorio 4.7, paso 37). Ejecutar UNA vez en PowerShell:
   powershell -ExecutionPolicy Bypass -File .\programar_tareas_windows.ps1
 Antes, guarde la credencial de MongoDB cifrada para su usuario (DPAPI):
   Get-Credential -Message "Usuario de MongoDB" | Export-Clixml "$HOME\.bdventas_mongo.xml"
 Para quitar las tareas:  Get-ScheduledTask BDventas* | Unregister-ScheduledTask -Confirm:$false
 (Requiere Windows: el módulo ScheduledTasks no existe en Linux/macOS.)
===================================================================== #>
$dir = $PSScriptRoot
$ps  = "powershell.exe"
function Nueva-Tarea([string]$nombre, [string]$script, $disparador) {
  $accion = New-ScheduledTaskAction -Execute $ps -WorkingDirectory $dir `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$dir\$script`""
  $config = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 1)
  Register-ScheduledTask -TaskName $nombre -Action $accion -Trigger $disparador -Settings $config `
    -Description "Laboratorio 4.7 - BDventas" -Force | Out-Null
  Write-Output "Tarea registrada: $nombre"
}
Nueva-Tarea "BDventas - Respaldo PostgreSQL" "respaldo_postgresql.ps1" (New-ScheduledTaskTrigger -Daily -At 2:00am)
Nueva-Tarea "BDventas - Respaldo MongoDB"    "respaldo_mongodb.ps1"    (New-ScheduledTaskTrigger -Daily -At 2:05am)
Nueva-Tarea "BDventas - Restauracion prueba" "restaurar_prueba.ps1"    (New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 2:30am)
$cadaHora = New-ScheduledTaskTrigger -Once -At (Get-Date).Date.AddHours(3) -RepetitionInterval (New-TimeSpan -Hours 1)
Nueva-Tarea "BDventas - Verificar alertas"   "verificar_alertas.ps1"   $cadaHora
Get-ScheduledTask -TaskName "BDventas*" | Select-Object TaskName, State
