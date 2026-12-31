$ErrorActionPreference = 'Stop'
if ($env:RELEASE_TAG -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $env:RELEASE_TAG.Length -gt 64) { throw 'Invalid release tag' }
if ($env:MANIFEST_SHA256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid approved manifest digest' }
if ($env:GITHUB_REPOSITORY -cne 'SpaceCorps/zombiesbysunday-releases') { throw 'Unexpected repository' }
# GitHub metadata and raw tools output are not printed.
$releaseJson = gh release view $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --json isDraft,tagName,assets 2>$null
if ($LASTEXITCODE -ne 0) { throw 'Cannot access draft candidate' }
$release = $releaseJson | ConvertFrom-Json
if (!$release.isDraft -or $release.tagName -cne $env:RELEASE_TAG) { throw 'Expected existing exact draft release' }
$names=@($release.assets | ForEach-Object {$_.name})
if ($names.Count -ne 1 -or $names[0] -cne 'release-manifest.json') { throw 'Paid release metadata only: binary or extra asset forbidden' }
$manifest=@($release.assets | Where-Object {$_.name -ceq 'release-manifest.json'})
if ($manifest.Count -ne 1 -or $manifest[0].size -gt 8192) { throw 'Manifest too large' }
$dir=Join-Path $env:RUNNER_TEMP ('candidate-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    gh release download $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --pattern 'release-manifest.json' --dir $dir *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Candidate download failed' }
    python scripts/verify_manifest.py $dir $env:RELEASE_TAG $env:MANIFEST_SHA256 --metadata-only *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Metadata verification failed' }
    Write-Output 'Approved metadata checksum and metadata-only release verified; no binary uploaded.'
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
