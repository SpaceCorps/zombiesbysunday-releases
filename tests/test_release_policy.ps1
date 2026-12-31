$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/release_policy.ps1')
function New-Release {
    return [PSCustomObject]@{isDraft=$true;tagName='v0.1.0';assets=@([PSCustomObject]@{name='release-manifest.json';size=132;id='asset-1';updatedAt='2026-12-31T12:00:00Z';digest=('sha256:'+('a'*64));state='uploaded'})}
}
$identity=Get-MetadataAssetIdentity (New-Release) 'v0.1.0' ('a'*64)
if (!$identity) { throw 'Valid release not accepted' }
function Expect-Rejection([scriptblock]$Mutation) {
    $release=New-Release
    & $Mutation $release
    $failed=$false
    try { Get-MetadataAssetIdentity $release 'v0.1.0' ('a'*64) | Out-Null } catch { $failed=$true }
    if (!$failed) { throw 'Invalid release unexpectedly accepted' }
}
Expect-Rejection {param($r) $r.isDraft=$false}
Expect-Rejection {param($r) $r.tagName='v0.2.0'}
Expect-Rejection {param($r) $r.assets+=@([PSCustomObject]@{name='paid.exe';size=20})}
Expect-Rejection {param($r) $r.assets[0].name='Release-Manifest.json'}
Expect-Rejection {param($r) $r.assets[0].size=0}
Expect-Rejection {param($r) $r.assets[0].size=8193}
Expect-Rejection {param($r) $r.assets[0].id=''}
Expect-Rejection {param($r) $r.assets[0].updatedAt=''}
Expect-Rejection {param($r) $r.assets[0].digest='sha256:'+('b'*64)}
Expect-Rejection {param($r) $r.assets[0].digest=''}
Expect-Rejection {param($r) $r.assets[0].state='new'}
$changed=New-Release;$changed.assets[0].id='asset-2'
if ((Get-MetadataAssetIdentity $changed 'v0.1.0' ('a'*64)) -ceq $identity) { throw 'Replaced candidate not distinguishable' }
Write-Output 'PASS: 13 release asset identity and metadata-only policy fixtures'
