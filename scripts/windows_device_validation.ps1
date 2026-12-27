param(
  [Parameter(Mandatory = $true)]
  [string]$ApplicationPath,

  [Parameter(Mandatory = $true)]
  [string]$ProbeUri,

  [string]$ExpectedPublicIp = '',

  [string]$OutputDirectory = 'device-evidence/windows',

  [switch]$TestCrashKillSwitch
)

$ErrorActionPreference = 'Stop'

function Assert-Administrator {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = [Security.Principal.WindowsPrincipal]::new($identity)
  if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'The Windows device validation harness must run as Administrator.'
  }
}

function Save-NetworkSnapshot([string]$Name) {
  $directory = New-Item -ItemType Directory -Force $OutputDirectory
  $snapshot = [ordered]@{
    capturedAtUtc = [DateTime]::UtcNow.ToString('o')
    adapters = @(Get-NetAdapter | Select-Object Name, InterfaceDescription, Status, ifIndex, MacAddress)
    ipConfiguration = @(Get-NetIPConfiguration | Select-Object InterfaceAlias, InterfaceIndex, IPv4Address, IPv6Address, IPv4DefaultGateway, IPv6DefaultGateway, DNSServer)
    routes = @(Get-NetRoute | Select-Object AddressFamily, DestinationPrefix, NextHop, InterfaceIndex, RouteMetric, Protocol, State)
    dns = @(Get-DnsClientServerAddress | Select-Object InterfaceAlias, InterfaceIndex, AddressFamily, ServerAddresses)
    ras = @(Get-VpnConnection -ErrorAction SilentlyContinue | Select-Object Name, ServerAddress, TunnelType, ConnectionStatus, SplitTunneling)
  }
  $snapshot | ConvertTo-Json -Depth 8 | Set-Content -Encoding UTF8 "$directory/$Name.json"
}

function Invoke-Probe {
  $response = Invoke-RestMethod -Uri $ProbeUri -TimeoutSec 15
  $text = if ($response -is [string]) { $response } else { $response | ConvertTo-Json -Depth 8 -Compress }
  return $text
}

Assert-Administrator
$resolvedApplication = (Resolve-Path $ApplicationPath).Path
New-Item -ItemType Directory -Force $OutputDirectory | Out-Null
Save-NetworkSnapshot 'before'
$existing = Get-VpnConnection -ErrorAction SilentlyContinue |
  Where-Object { $_.Name -like 'ESMAIRO-V-*' -and $_.ConnectionStatus -eq 'Connected' }
if ($null -ne $existing) {
  throw 'An ESMAIRO V RAS connection already exists before launch; clear the lab baseline to avoid false attribution.'
}

$process = Start-Process -FilePath $resolvedApplication -PassThru
$deadline = [DateTime]::UtcNow.AddSeconds(120)
$connection = $null
while ([DateTime]::UtcNow -lt $deadline) {
  $connection = Get-VpnConnection -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -like 'ESMAIRO-V-*' -and $_.ConnectionStatus -eq 'Connected' } |
    Select-Object -First 1
  if ($null -ne $connection) { break }
  Start-Sleep -Seconds 2
}
if ($null -eq $connection) {
  Save-NetworkSnapshot 'connection-timeout'
  throw 'No verified ESMAIRO V RAS connection appeared within 120 seconds. Pre-provision a default profile and enable Connect on launch.'
}

Save-NetworkSnapshot 'connected'
$probe = Invoke-Probe
$probe | Set-Content -Encoding UTF8 "$OutputDirectory/connected-probe.txt"
if ($ExpectedPublicIp -ne '' -and $probe -notmatch [Regex]::Escape($ExpectedPublicIp)) {
  throw "The connected probe did not contain the expected public IP $ExpectedPublicIp."
}

if ($TestCrashKillSwitch) {
  Stop-Process -Id $process.Id -Force
  Start-Sleep -Seconds 3
  $leaked = $false
  try {
    $null = Invoke-Probe
    $leaked = $true
  } catch {
    $_.Exception.Message | Set-Content -Encoding UTF8 "$OutputDirectory/crash-block.txt"
  }
  Save-NetworkSnapshot 'after-crash'
  if ($leaked) {
    throw 'Traffic remained reachable after a forced process crash; kill-switch validation failed.'
  }

  $cleanup = Join-Path (Split-Path $resolvedApplication) 'esmairo_v_cleanup.exe'
  if (-not (Test-Path $cleanup)) {
    throw 'The WFP cleanup utility is missing from the Windows bundle.'
  }
  & $cleanup
  if ($LASTEXITCODE -ne 0) { throw 'The WFP cleanup utility failed.' }
  $null = Invoke-Probe
  Save-NetworkSnapshot 'after-cleanup'
} else {
  Stop-Process -Id $process.Id -Force
  Start-Sleep -Seconds 2
  $cleanup = Join-Path (Split-Path $resolvedApplication) 'esmairo_v_cleanup.exe'
  if (-not (Test-Path $cleanup)) {
    throw 'The native cleanup utility is missing from the Windows bundle.'
  }
  & $cleanup
  if ($LASTEXITCODE -ne 0) { throw 'Native RAS/route/WFP cleanup failed.' }
  Save-NetworkSnapshot 'after-cleanup'
}

@{
  status = 'DEVICE VERIFIED'
  connectionName = $connection.Name
  crashKillSwitchTested = [bool]$TestCrashKillSwitch
  capturedAtUtc = [DateTime]::UtcNow.ToString('o')
} | ConvertTo-Json | Set-Content -Encoding UTF8 "$OutputDirectory/result.json"
