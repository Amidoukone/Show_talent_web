param(
    [Parameter(Mandatory = $true)][string]$Receipt,
    [string]$MobileRepoPath = $env:ADFOOT_MOBILE_REPO,
    [string]$BundlePath,
    [switch]$CompareWeb
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$portal = Split-Path -Parent $PSScriptRoot
if (-not $MobileRepoPath) {
    $MobileRepoPath = Join-Path $portal '../../MOBILE/Show-Talent'
}
$mobile = (Resolve-Path -LiteralPath $MobileRepoPath).Path
$expected = Get-Content -LiteralPath $Receipt -Raw -Encoding UTF8 | ConvertFrom-Json
if ($expected.candidate -cnotmatch '^\d+\.\d+\.\d+\+\d+$') { throw 'Invalid candidate' }
$version = $expected.candidate.Replace('+', '-')
if (-not $BundlePath) { $BundlePath = Join-Path $mobile "artifacts/release-$version" }

function Assert-FileHash([string]$Path, [string]$Digest) {
    if ((Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -ne $Digest) {
        throw "SHA-256 mismatch: $Path"
    }
}

# Do not trust a replacement manifest delivered alongside a replacement binary.
$sums = Join-Path $BundlePath 'SHA256SUMS'
Assert-FileHash $sums $expected.sumsSha256
$names = @("adfoot-admin-$version.zip", "adfoot-site-$version.zip",
           "adfoot-android-$version.aab", 'manifest.json', 'BILAN.md')
$hashes = @{}
foreach ($line in Get-Content -LiteralPath $sums) {
    if ($line -cnotmatch '^([a-f0-9]{64})  (.+)$') { throw 'Invalid SHA256SUMS' }
    $name = $Matches[2]
    if ($name -cnotin $names -or $hashes.ContainsKey($name)) { throw "Unexpected entry: $name" }
    $hashes[$name] = $Matches[1]
    Assert-FileHash (Join-Path $BundlePath $name) $hashes[$name]
}
if ($hashes.Count -ne $names.Count) { throw 'Incomplete SHA256SUMS' }
$manifest = Get-Content -LiteralPath (Join-Path $BundlePath 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if ($manifest.candidate -cne $expected.candidate) { throw 'Unexpected version' }
foreach ($name in $names[0..2]) {
    $file = Get-Item -LiteralPath (Join-Path $BundlePath $name)
    if ($manifest.files.$name.sha256 -ne $hashes[$name] -or $manifest.files.$name.bytes -ne $file.Length) {
        throw "Manifest mismatch: $name"
    }
}

# Verify the frozen commits, independently of any later work on master.
foreach ($repo in 'mobile', 'portal') {
    $root = if ($repo -eq 'mobile') { $mobile } else { $portal }
    $commit = git -C $root rev-parse --verify "refs/heads/$($expected.branch)^{commit}"
    if ($LASTEXITCODE -ne 0 -or $commit -cne $expected.$repo) { throw "Wrong release branch: $repo" }
    $parent = git -C $root rev-parse --verify "$commit^"
    if ($LASTEXITCODE -ne 0 -or $parent -cne $manifest.source.$repo.head) { throw "Wrong base: $repo" }
    Write-Output "$repo $commit"
}

function Compare-WebArchive([string]$Archive, [string]$Root) {
    # Exact file list for this pair of Hosting targets. Keep .well-known.
    $rootPath = (Resolve-Path -LiteralPath $Root).Path
    $files = [Collections.Generic.Dictionary[string,string]]::new([StringComparer]::Ordinal)
    foreach ($file in Get-ChildItem -LiteralPath $rootPath -Recurse -File -Force) {
        $name = $file.FullName.Substring($rootPath.Length + 1).Replace('\', '/')
        if ($name -in '.last_build_id', 'firebase.json' -or $name -like '*.draft.html') { continue }
        $files.Add($name, $file.FullName)
    }
    $zip = [IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        foreach ($entry in $zip.Entries) {
            $name = $entry.FullName
            if (-not $files.ContainsKey($name)) { throw "Unexpected or duplicate file: $name" }
            $stream = $entry.Open()
            try { Assert-FileHash $files[$name] (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
            finally { $stream.Dispose() }
            [void]$files.Remove($name)
        }
        if ($files.Count) { throw "Missing files: $($files.Keys -join ', ')" }
        Write-Output "$($zip.Entries.Count) files match $Archive"
    } finally { $zip.Dispose() }
}

if ($CompareWeb) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Compare-WebArchive (Join-Path $BundlePath $names[0]) (Join-Path $portal 'build/web')
    Compare-WebArchive (Join-Path $BundlePath $names[1]) (Join-Path $mobile 'site_pub')
}
Write-Output "Verified local archives and release commits for $($expected.candidate)."
