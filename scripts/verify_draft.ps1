$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'release_policy.ps1')
if ($env:RELEASE_TAG -cnotmatch '^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$' -or $env:RELEASE_TAG.Length -gt 64) { throw 'Invalid release tag' }
if ($env:MANIFEST_SHA256 -cnotmatch '^[a-f0-9]{64}$') { throw 'Invalid approved manifest digest' }
if ($env:GITHUB_REPOSITORY -cne 'SpaceCorps/zombiesbysunday-releases' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Unexpected execution environment' }
$notes=Join-Path (Split-Path $PSScriptRoot -Parent) ('patch-notes/'+$env:RELEASE_TAG.Substring(1)+'/notes.md')
if (!(Test-Path -LiteralPath $notes -PathType Leaf)) { throw 'No reviewed patch notes for this version' }
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false) # gh writes UTF-8
# GitHub metadata and raw tools output are not printed.
function Read-DraftAssetIdentity {
    $releaseJson=gh release view $env:RELEASE_TAG --repo $env:GITHUB_REPOSITORY --json isDraft,tagName,name,assets,body 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'Cannot access draft candidate' }
    $release=$releaseJson|ConvertFrom-Json
    Assert-ReleaseText $release $env:RELEASE_TAG ([IO.File]::ReadAllText($notes))
    Get-MetadataAssetIdentity $release $env:RELEASE_TAG $env:MANIFEST_SHA256
}
$identity=Read-DraftAssetIdentity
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
        if ((Read-DraftAssetIdentity) -cne $identity) { throw 'Draft asset changed during verification; request new independent approval' }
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
