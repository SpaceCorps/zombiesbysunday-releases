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
Expect-Rejection {$env:FIXTURE_FREE_BYTES='12884901888'}
Write-Output 'PASS: 9 exact-revision / enablement / disk policy fixtures'

. (Join-Path (Split-Path $PSScriptRoot -Parent) 'scripts/private_source_policy.ps1')
$budget=Get-ReleasePhaseBudget 100MB 4GB
if ($budget.build -ne (2*100MB+13GB) -or $budget.fetch_art_free -ne 9GB -or $budget.peak -ge (2*100MB+4*4GB+12GB)) { throw 'Incorrect sequential phase budget' }
Assert-AvailableCapacity $budget.peak $budget.peak
function Expect-GuardRejection([scriptblock]$Action) {
    $failed=$false;try { & $Action } catch {$failed=$true}
    if (!$failed) { throw 'Unsafe capacity/cleanup action unexpectedly accepted' }
}
Expect-GuardRejection {Assert-AvailableCapacity ($budget.peak-1) $budget.peak}
$fixture=Join-Path ([IO.Path]::GetFullPath([IO.Path]::GetTempPath())) ('ob-cleanup-fixture-'+[guid]::NewGuid().ToString('N'))
$root=Join-Path $fixture 'private-windows-candidate';$outside=Join-Path $fixture 'outside'
New-Item -ItemType Directory -Path $root,$outside | Out-Null
Set-Content -LiteralPath (Join-Path $outside 'untouched.txt') -Value 'fixture'
$src='a'*40;$art='b'*40;$run='12';$attempt='1'
$marker=[ordered]@{run_id=$run;attempt=$attempt;source_sha=$src;art_sha=$art}
[IO.File]::WriteAllText((Join-Path $root 'owned-job.json'),($marker|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
$target=Join-Path $root 'cargo-target';New-Item -ItemType Directory -Path $target|Out-Null
Set-Content -LiteralPath (Join-Path $target 'fixture.txt') -Value 'fixture'
Remove-OwnedReleaseChild $root $fixture $run $attempt $src $art 'cargo-target'
if ((Test-Path -LiteralPath $target) -or !(Test-Path -LiteralPath (Join-Path $outside 'untouched.txt'))) { throw 'Owned cleanup did not preserve unrelated fixture' }
Expect-GuardRejection {Remove-OwnedReleaseChild $root $fixture $run $attempt $src $art '../outside'}
Expect-GuardRejection {Remove-OwnedReleaseChild $root $fixture $run $attempt $src $art 'build-state'}
Expect-GuardRejection {Remove-OwnedReleaseChild $root $fixture $run '2' $src $art 'cargo-home'}
if ($IsWindows) {
    $target=Join-Path $root 'cargo-home';New-Item -ItemType Directory -Path $target|Out-Null
    New-Item -ItemType Junction -Path (Join-Path $target 'escape') -Target $outside|Out-Null
    Expect-GuardRejection {Remove-OwnedReleaseChild $root $fixture $run $attempt $src $art 'cargo-home'}
    if (!(Test-Path -LiteralPath (Join-Path $outside 'untouched.txt'))) { throw 'Junction target modified' }
}
Write-Output 'PASS: sequential budget boundary and owned cleanup fixtures'
