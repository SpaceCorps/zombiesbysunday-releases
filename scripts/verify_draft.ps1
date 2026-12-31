$ErrorActionPreference = 'Stop'
if ($env:RELEASE_TAG -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $env:RELEASE_TAG.Length -gt 64) { throw 'Invalid release tag' }
if ($env:MANIFEST_SHA256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid approved manifest digest' }
if ($env:RELEASE_SIGNER_SHA256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Approved publisher cert pin missing or invalid' }
if ($env:GITHUB_REPOSITORY -cne 'SpaceCorps/zombiesbysunday-releases') { throw 'Unexpected repository' }
# GitHub metadata and raw tools output are not printed.
$releaseJson = gh release view $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --json isDraft,tagName,assets 2>$null
if ($LASTEXITCODE -ne 0) { throw 'Cannot access draft candidate' }
$release = $releaseJson | ConvertFrom-Json
if (!$release.isDraft -or $release.tagName -cne $env:RELEASE_TAG) { throw 'Expected existing exact draft release' }
$names=@($release.assets | ForEach-Object {$_.name})
$installer=@($names | Where-Object {$_ -ceq 'zombiesbysunday-windows-x64.exe' -or $_ -ceq 'zombiesbysunday-windows-x64.msi'})
if ($names.Count -ne 2 -or $installer.Count -ne 1 -or $names -cnotcontains 'release-manifest.json') { throw 'Unexpected assets' }
$manifest=@($release.assets | Where-Object {$_.name -ceq 'release-manifest.json'})
if ($manifest.Count -ne 1 -or $manifest[0].size -gt 8192) { throw 'Manifest too large' }
$binary=@($release.assets | Where-Object {$_.name -ceq $installer[0]})
if ($binary[0].size -le 0 -or $binary[0].size -gt 2147483648) { throw 'Binary size outside policy' }
$dir=Join-Path $env:RUNNER_TEMP ('candidate-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    gh release download $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --pattern 'release-manifest.json' --pattern $installer[0] --dir $dir *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Candidate download failed' }
    $filename=python scripts/verify_manifest.py $dir $env:RELEASE_TAG $env:MANIFEST_SHA256
    if ($LASTEXITCODE -ne 0 -or $filename -cne $installer[0]) { throw 'Manifest verification failed' }
    $sig=Get-AuthenticodeSignature -LiteralPath (Join-Path $dir $filename)
    if ($sig.Status -ne 'Valid' -or !$sig.SignerCertificate) { throw 'Invalid installer Authenticode signature' }
    $hash=[Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData($sig.SignerCertificate.RawData)).ToLowerInvariant()
    if ($hash -cne $env:RELEASE_SIGNER_SHA256) { throw 'Unexpected installer publisher certificate' }
    Write-Output 'Approved checksum, exact allowlisted assets and publisher signature verified.'
    if ($env:PUBLISH_CANDIDATE -ceq 'true') {
        if ($env:ENABLE_PUBLICATION -cne 'true') { throw 'Publication disabled' }
        gh release edit $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --draft=false *> $null
        if ($LASTEXITCODE -ne 0) { throw 'Publication failed' }
        Write-Output 'Approved draft published.'
    }
} finally {
    # GitHub-hosted ephemeral runner, verified private temp child directory only.
    $target=[System.IO.Path]::GetFullPath($dir)
    $parent=[System.IO.Path]::GetFullPath($env:RUNNER_TEMP).TrimEnd([System.IO.Path]::DirectorySeparatorChar)+[System.IO.Path]::DirectorySeparatorChar
    if ($target.StartsWith($parent,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path -Leaf $target) -match '^candidate-[a-f0-9]{32}$') {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
