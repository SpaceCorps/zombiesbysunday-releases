$ErrorActionPreference='Stop'
$script=Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/private_source_build.ps1'
$env:SOURCE_BUILD_ENABLED='true';$env:PRIVATE_UPLOAD_ENABLED='true'
$env:SOURCE_SHA='a'*40;$env:ART_SHA='b'*40
$env:APPROVED_SOURCE_SHA=$env:SOURCE_SHA;$env:APPROVED_ART_SHA=$env:ART_SHA
$env:APPROVED_RUNTIME_ART_BYTES='4294967296';$env:APPROVED_SOURCE_BYTES='104857600';$env:FIXTURE_FREE_BYTES='68719476736'
& $script -Phase Check
function Expect-Rejection([scriptblock]$Mutation) {
    & $Mutation
    $failed=$false
    try { & $script -Phase Check } catch { $failed=$true }
    if (!$failed) { throw 'Invalid policy unexpectedly passed' }
    $env:SOURCE_BUILD_ENABLED='true';$env:PRIVATE_UPLOAD_ENABLED='true'
    $env:SOURCE_SHA='a'*40;$env:ART_SHA='b'*40
    $env:APPROVED_SOURCE_SHA=$env:SOURCE_SHA;$env:APPROVED_ART_SHA=$env:ART_SHA
$env:APPROVED_RUNTIME_ART_BYTES='4294967296';$env:APPROVED_SOURCE_BYTES='104857600';$env:FIXTURE_FREE_BYTES='68719476736'
}
Expect-Rejection {$env:SOURCE_BUILD_ENABLED='false'}
Expect-Rejection {$env:PRIVATE_UPLOAD_ENABLED='false'}
Expect-Rejection {$env:SOURCE_SHA='main'}
Expect-Rejection {$env:ART_SHA='c'*40}
Expect-Rejection {$env:APPROVED_SOURCE_SHA=''}
Expect-Rejection {$env:APPROVED_RUNTIME_ART_BYTES=''}
Expect-Rejection {$env:APPROVED_SOURCE_BYTES='0'}
Expect-Rejection {$env:FIXTURE_FREE_BYTES='15032385536'}
Write-Output 'PASS: 9 exact-revision / enablement / disk policy fixtures'
