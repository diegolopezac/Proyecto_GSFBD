<# =====================================================================
 credenciales_mongo.ps1 — Funciones compartidas para obtener las credenciales de MongoDB
 SIN escribirlas en los scripts ni en el repositorio. Orden de búsqueda:
   1) variables de entorno MONGO_USUARIO y MONGO_CLAVE
   2) archivo cifrado por Windows (DPAPI) creado una sola vez con:
        Get-Credential -Message "Usuario de MongoDB" | Export-Clixml "$HOME\.bdventas_mongo.xml"
      Solo el mismo usuario, en el mismo equipo, puede descifrarlo.
===================================================================== #>
function Get-CredencialMongo {
  if ($env:MONGO_USUARIO -and $env:MONGO_CLAVE) {
    return @{ Usuario = $env:MONGO_USUARIO; Clave = $env:MONGO_CLAVE }
  }
  $archivo = Join-Path $HOME ".bdventas_mongo.xml"
  if (Test-Path $archivo) {
    $cred = Import-Clixml $archivo
    return @{ Usuario = $cred.UserName; Clave = $cred.GetNetworkCredential().Password }
  }
  throw "No hay credenciales: defina MONGO_USUARIO/MONGO_CLAVE o cree $archivo con Export-Clixml."
}
# Escribe la clave en un archivo temporal (permisos 600) dentro del contenedor para --config
function Set-ConfigTemporal([string]$Contenedor, [string]$Ruta, [string]$Clave) {
  ('password: "{0}"' -f $Clave) | docker exec -i $Contenedor sh -c "umask 077; tr -d '\r' > $Ruta"
}
