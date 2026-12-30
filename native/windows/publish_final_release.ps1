[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Tag,
    [Parameter(Mandatory=$true)][string]$Repository,
    [Parameter(Mandatory=$true)][string]$TargetCommit,
    [Parameter(Mandatory=$true)][string]$ApkInput,
    [Parameter(Mandatory=$true)][string]$MsiInput,
    [Parameter(Mandatory=$true)][string]$PortableZipInput
)

$ErrorActionPreference = 'Stop'

function Resolve-SingleFile {
    param(
        [string]$Path,
        [string]$Pattern,
        [string]$RequiredName
    )
    $item = Get-Item -LiteralPath $Path -ErrorAction Stop
    if ($item.PSIsContainer) {
        $matches = @(Get-ChildItem -LiteralPath $Path -Recurse -File -Filter $Pattern)
        if ($Pattern -eq '*.msi') {
            # The upgrade package is built solely by the MSI lifecycle test.
            # Do not let a broad artifact directory accidentally make it a
            # release input; an explicit test-MSI path is rejected below too.
            $testOnly = @($matches | Where-Object { $_.Name -ilike 'ESMAIRO-V-UpgradeTest.msi' })
            if ($testOnly.Count -gt 0) {
                Write-Output "::notice::Excluding test-only MSI package(s): $($testOnly.Name -join ', ')"
                $matches = @($matches | Where-Object { $_.Name -notilike 'ESMAIRO-V-UpgradeTest.msi' })
            }
        }
        if ($RequiredName) {
            $matches = @($matches | Where-Object { $_.Name -eq $RequiredName })
        }
        if ($matches.Count -ne 1) {
            throw "Expected exactly one release $Pattern under $Path; found $($matches.Count)"
        }
        return $matches[0].FullName
    }
    if ($item.Name -notlike $Pattern) {
        throw "Expected a $Pattern input file, got: $($item.FullName)"
    }
    if ($item.Name -ilike 'ESMAIRO-V-UpgradeTest.msi') {
        throw "Refusing to publish the test-only upgrade MSI: $($item.FullName)"
    }
    if ($RequiredName -and $item.Name -ne $RequiredName) {
        throw "Expected release MSI $RequiredName, got: $($item.Name)"
    }
    return $item.FullName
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

$apk = Resolve-SingleFile $ApkInput '*.apk'
$msi = Resolve-SingleFile $MsiInput '*.msi' -RequiredName 'ESMAIRO-V-Setup.msi'
$zip = Resolve-SingleFile $PortableZipInput '*.zip'
$files = @($apk, $msi, $zip)
foreach ($file in $files) {
    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "Missing artifact: $file" }
    if ([System.IO.Path]::GetFileName($file) -ilike 'ESMAIRO-V-UpgradeTest.msi') {
        throw "Refusing to publish the test-only upgrade MSI: $file"
    }
}

# The manifest is generated from the actual bytes that will be uploaded, not
# from GitHub Actions archive metadata or a previous release.
$checksumLines = @()
foreach ($file in $files) {
    $item = Get-Item -LiteralPath $file
    $hash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
    $checksumLines += ('{0}  {1}' -f $hash, $item.Name)
    Write-Output "::notice::Final artifact $($item.Name): size=$($item.Length) bytes; SHA256=$hash"
}
$manifest = Join-Path $env:TEMP 'ESMAIRO-V-SHA256.txt'
if (Test-Path -LiteralPath $manifest) { Remove-Item -LiteralPath $manifest -Force }
try {
    $checksumLines | Set-Content -LiteralPath $manifest -Encoding ascii
    $allFiles = @($files) + @($manifest)

    $existing = @(& gh release view $Tag --repo $Repository --json tagName 2>$null)
    $viewExitCode = $LASTEXITCODE
    if ($viewExitCode -ne 0) {
        $notes = @(
            "Final same-commit build: $TargetCommit",
            "CI run: $env:GITHUB_RUN_ID",
            'Automated Flutter, Android, Windows installer and Go checks must pass before publication.',
            'Physical-device UI, shortcut, native VPN handshake/traffic, DNS/IPv6/split-tunnel and production-signing validation remain separate.'
        ) -join [Environment]::NewLine
        Invoke-Gh -Arguments @(
            'release', 'create', $Tag,
            '--repo', $Repository,
            '--target', $TargetCommit,
            '--title', "ESMAIRO-V final $TargetCommit",
            '--notes', $notes
        )
    } else {
        Write-Output "Using existing GitHub Release: $Tag"
    }

    $uploadArgs = @('release', 'upload', $Tag) + $allFiles + @('--repo', $Repository, '--clobber')
    Invoke-Gh -Arguments $uploadArgs

    $apiOutput = @(& gh api "repos/$Repository/releases/tags/$Tag" 2>&1)
    $apiExitCode = $LASTEXITCODE
    if ($apiExitCode -ne 0) {
        $detail = ($apiOutput | ForEach-Object { $_.ToString() }) -join ' '
        throw "Could not read final release assets: $detail"
    }
    $releaseJson = ($apiOutput | ForEach-Object { $_.ToString() }) -join [Environment]::NewLine
    $release = ConvertFrom-Json -InputObject $releaseJson
    $assets = @($release.assets)
    if ($assets.Count -ne $allFiles.Count) {
        throw "Expected $($allFiles.Count) final assets, found $($assets.Count)"
    }
    if ($assets | Where-Object { $_.name -ilike 'ESMAIRO-V-UpgradeTest.msi' }) {
        throw 'The test-only upgrade MSI must never be a final release asset'
    }

    foreach ($file in $allFiles) {
        $name = [System.IO.Path]::GetFileName($file)
        $asset = $assets | Where-Object { $_.name -eq $name } | Select-Object -First 1
        if ($null -eq $asset) { throw "Final release asset is missing: $name" }
        $localItem = Get-Item -LiteralPath $file
        $localHash = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        if ([int64]$asset.size -ne $localItem.Length) {
            throw "Release asset size differs from local file: $name"
        }
        if ($asset.digest -and $asset.digest -ne "sha256:$($localHash.ToLowerInvariant())") {
            throw "Release asset digest differs from local file: $name"
        }

        $download = Join-Path $env:TEMP ("esmairo-final-" + [guid]::NewGuid().ToString('N') + '-' + $name)
        try {
            # Download the stable browser URL and compare the actual bytes. This
            # is intentionally independent of the Actions artifact archive hash.
            Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $download -UseBasicParsing
            $downloadedItem = Get-Item -LiteralPath $download
            $downloadedHash = (Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash
            if ($downloadedItem.Length -ne $localItem.Length -or $downloadedHash -ine $localHash) {
                throw "Downloaded final asset failed integrity verification: $name"
            }
            Write-Output "::notice::Verified final download $($asset.browser_download_url): size=$($downloadedItem.Length) bytes; SHA256=$downloadedHash"
        } finally {
            if (Test-Path -LiteralPath $download) { Remove-Item -LiteralPath $download -Force }
        }
    }
    Write-Output "::notice::Final GitHub Release: https://github.com/$Repository/releases/tag/$Tag"
} finally {
    if (Test-Path -LiteralPath $manifest) { Remove-Item -LiteralPath $manifest -Force }
}
