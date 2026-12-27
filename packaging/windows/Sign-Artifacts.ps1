param(
  [Parameter(Mandatory = $true)]
  [string]$CertificatePath,

  [Parameter(Mandatory = $true)]
  [string]$CertificatePassword,

  [Parameter(Mandatory = $true)]
  [string[]]$Artifacts,

  [string]$TimestampUrl = 'http://timestamp.digicert.com'
)

$ErrorActionPreference = 'Stop'
$signtool = (Get-Command signtool.exe -ErrorAction Stop).Source

foreach ($artifact in $Artifacts) {
  $resolved = (Resolve-Path $artifact).Path
  & $signtool sign /fd SHA256 /td SHA256 /tr $TimestampUrl `
    /f $CertificatePath /p $CertificatePassword $resolved
  if ($LASTEXITCODE -ne 0) {
    throw "Authenticode signing failed for $resolved"
  }
  & $signtool verify /pa /all /v $resolved
  if ($LASTEXITCODE -ne 0) {
    throw "Authenticode verification failed for $resolved"
  }
}
