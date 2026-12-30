[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Tag,
    [Parameter(Mandatory=$true)][string]$Repository,
    [Parameter(Mandatory=$true)][string]$TargetCommit,
    [Parameter(Mandatory=$true)][string]$MsiPath,
    [Parameter(Mandatory=$true)][string]$PortableZipPath,
    [Parameter(Mandatory=$true)][string]$ChecksumPath
)

$ErrorActionPreference = 'Stop'

function Assert-File {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "File not found: $Path"
    }
}

function Invoke-Gh {
    param([string[]]$Arguments)
    $output = @(& gh @Arguments 2>&1)
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        $detail = ($output | ForEach-Object { $_.ToString() }) -join ' '
        throw "gh failed ($($Arguments -join ' ')): $detail"
    }
    $output | ForEach-Object { Write-Output $_ }
}

$files = @($MsiPath, $PortableZipPath, $ChecksumPath)
foreach ($file in $files) {
    Assert-File $file
    if ([System.IO.Path]::GetFileName($file) -ilike 'ESMAIRO-V-UpgradeTest.msi') {
        throw "Refusing to publish the test-only upgrade MSI: $file"
    }
}
# The 0.1.1 package exists only to exercise MajorUpgrade in test_msi.ps1.
# Do not allow a caller to publish it under either its test name or another name.
if ([System.IO.Path]::GetFileName($MsiPath) -ne 'ESMAIRO-V-Setup.msi') {
    throw "Expected the release MSI to be named ESMAIRO-V-Setup.msi: $MsiPath"
}

# A release is created only when it does not already exist. Uploads use
# --clobber so retrying the same CI run does not create duplicate assets.
$existing = @(& gh release view $Tag --repo $Repository --json tagName 2>$null)
$viewExitCode = $LASTEXITCODE
if ($viewExitCode -ne 0) {
    $notes = "Corrected Windows MSI and portable ZIP. CI run: $env:GITHUB_RUN_ID. Real-PC visual and VPN validation is still required."
    $createArgs = @(
        'release', 'create', $Tag,
        '--repo', $Repository,
        '--target', $TargetCommit,
        '--title', "ESMAIRO-V Windows corrected $TargetCommit",
        '--notes', $notes,
        '--prerelease'
    )
    Invoke-Gh -Arguments $createArgs
} else {
    Write-Output "Using existing GitHub Release: $Tag"
}

$uploadArgs = @('release', 'upload', $Tag) + $files + @('--repo', $Repository, '--clobber')
Invoke-Gh -Arguments $uploadArgs

# Read stable browser download URLs, not the short-lived signed redirect URLs.
$apiArgs = @(
    'api', "repos/$Repository/releases/tags/$Tag",
    '--jq', '.assets[] | {name, url: .browser_download_url, size}'
)
$apiOutput = @(& gh @apiArgs 2>&1)
$apiExitCode = $LASTEXITCODE
if ($apiExitCode -ne 0) {
    $detail = ($apiOutput | ForEach-Object { $_.ToString() }) -join ' '
    throw "Could not read release assets: $detail"
}
$assets = @($apiOutput |
    Where-Object { $_.ToString().Trim().StartsWith('{') } |
    ForEach-Object { $_ | ConvertFrom-Json })
if ($assets | Where-Object { $_.name -ilike 'ESMAIRO-V-UpgradeTest.msi' }) {
    throw 'The test-only upgrade MSI must never be a release asset'
}

foreach ($file in $files) {
    $name = [System.IO.Path]::GetFileName($file)
    $asset = $assets | Where-Object { $_.name -eq $name } | Select-Object -First 1
    if ($null -eq $asset) {
        throw "Release asset was not uploaded: $name"
    }
    $localItem = Get-Item -LiteralPath $file
    if ([int64]$asset.size -ne $localItem.Length) {
        throw "Release asset size differs from local file: $name"
    }

    $download = Join-Path $env:TEMP ("esmairo-release-" + [guid]::NewGuid().ToString('N') + '-' + $name)
    try {
        # The repository is public; this follows GitHub's redirect and verifies
        # the actual bytes served at the stable release URL.
        Invoke-WebRequest -Uri $asset.url -OutFile $download -UseBasicParsing
        $downloadedItem = Get-Item -LiteralPath $download
        $localHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        $downloadedHash = (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash
        if ($downloadedItem.Length -ne $localItem.Length -or $downloadedHash -ine $localHash) {
            throw "Downloaded release asset failed integrity verification: $name"
        }
        Write-Output "::notice::Verified release asset $($asset.url): size=$($downloadedItem.Length) bytes; SHA256=$downloadedHash"
    } finally {
        if (Test-Path -LiteralPath $download) {
            Remove-Item -LiteralPath $download -Force
        }
    }
}

Write-Output "::notice::GitHub Release: https://github.com/$Repository/releases/tag/$Tag"
