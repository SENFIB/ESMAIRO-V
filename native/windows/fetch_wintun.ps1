param(
    [Parameter(Mandatory=$true)][string]$Destination
)
$ErrorActionPreference = 'Stop'
$version = '0.14.1'
$expectedSha256 = '07c256185d6ee3652e09fa55c0b673e2624b565e02c4b9091c79ca7d2f24ef51'
$url = "https://www.wintun.net/builds/wintun-$version.zip"
$work = Join-Path $env:TEMP "esmairo-wintun-$version"
New-Item -ItemType Directory -Force -Path $work, $Destination | Out-Null
$archive = Join-Path $work "wintun.zip"
Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $archive
$actual = (Get-FileHash -Algorithm SHA256 $archive).Hash.ToLowerInvariant()
if ($actual -ne $expectedSha256) {
    throw "Wintun archive SHA-256 mismatch: expected $expectedSha256, got $actual"
}
Expand-Archive -Path $archive -DestinationPath $work -Force
$dll = Get-ChildItem -Path $work -Recurse -Filter 'wintun.dll' |
    Where-Object { $_.FullName -match '[\\/]amd64[\\/]' } |
    Select-Object -First 1
if ($null -eq $dll) { throw 'The Wintun archive did not contain the amd64 DLL' }
Copy-Item -Path $dll.FullName -Destination (Join-Path $Destination 'wintun.dll') -Force
Write-Output "Installed verified Wintun $version amd64 DLL in $Destination"
