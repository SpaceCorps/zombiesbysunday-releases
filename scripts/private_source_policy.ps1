# Conservative phase capacities and deletion guards. Testable without credentials or network.
function Get-ReleasePhaseBudget([long]$SourceBytes,[long]$ArtBytes,[long]$RuntimeAllowance=512MB,[long]$BuildReserve=12GB) {
    if ($SourceBytes -le 0 -or $ArtBytes -le 0 -or $RuntimeAllowance -le 0 -or $BuildReserve -lt 12GB) { throw 'Invalid phase budget' }
    $build=2*$SourceBytes+$BuildReserve+$RuntimeAllowance+512MB
    $fetchArt=2*$ArtBytes+1GB
    # ZIP output may grow slightly for incompressible input; reserve entry overhead/headroom.
    $archive=[long][Math]::Ceiling(1.02*($ArtBytes+$RuntimeAllowance))+512MB
    $artPeak=2*$SourceBytes+$RuntimeAllowance+$fetchArt
    $archivePeak=2*$SourceBytes+$RuntimeAllowance+$ArtBytes+$archive
    [PSCustomObject]@{build=$build;fetch_art_free=$fetchArt;archive_free=$archive;peak=[Math]::Max($build,[Math]::Max($artPeak,$archivePeak))}
}
function Assert-AvailableCapacity([long]$Available,[long]$Required) {
    if ($Available -lt $Required) { throw 'Insufficient free disk for approved release phase; do not activate or bypass this runner' }
}
function Assert-OwnedReleaseRoot([string]$Root,[string]$RunnerTemp,[string]$RunId,[string]$Attempt,[string]$SourceSha,[string]$ArtSha) {
    $expected=Join-Path ([IO.Path]::GetFullPath($RunnerTemp)) 'private-windows-candidate'
    $full=[IO.Path]::GetFullPath($Root)
    if (!$full.Equals($expected,[StringComparison]::OrdinalIgnoreCase) -or !(Test-Path -LiteralPath $full -PathType Container)) { throw 'Unexpected owned release root' }
    $item=Get-Item -LiteralPath $full -Force
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint -or !(Resolve-Path -LiteralPath $full).Path.Equals($full,[StringComparison]::OrdinalIgnoreCase)) { throw 'Unsafe owned release root' }
    $marker=Join-Path $full 'owned-job.json'
    if (!(Test-Path -LiteralPath $marker -PathType Leaf) -or ((Get-Item -LiteralPath $marker -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Missing safe ownership marker' }
    $m=Get-Content -LiteralPath $marker -Raw|ConvertFrom-Json
    if ($m.run_id -cne $RunId -or $m.attempt -cne $Attempt -or $m.source_sha -cne $SourceSha -or $m.art_sha -cne $ArtSha) { throw 'Release ownership marker mismatch' }
    return $full
}
function Remove-OwnedReleaseChild([string]$Root,[string]$RunnerTemp,[string]$RunId,[string]$Attempt,[string]$SourceSha,[string]$ArtSha,[string]$Child) {
    # Scope is explicit, never a caller-controlled path or a shared user cache.
    if ($Child -cnotin @('cargo-target','cargo-home','space3d','art')) { throw 'Child outside allowed private job cleanup set' }
    $owned=Assert-OwnedReleaseRoot $Root $RunnerTemp $RunId $Attempt $SourceSha $ArtSha
    $target=Join-Path $owned $Child
    if (!(Test-Path -LiteralPath $target)) { return }
    $resolved=(Resolve-Path -LiteralPath $target).Path
    if (!$resolved.Equals($target,[StringComparison]::OrdinalIgnoreCase) -or !(Split-Path -Parent $resolved).Equals($owned,[StringComparison]::OrdinalIgnoreCase)) { throw 'Cleanup target outside owned root' }
    if (!(Test-Path -LiteralPath $resolved -PathType Container) -or ((Get-Item -LiteralPath $resolved -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'Unsafe cleanup target' }
    # Get-ChildItem does not follow directory links unless explicitly asked; reject links anywhere.
    if (Get-ChildItem -LiteralPath $resolved -Force -Recurse -Attributes ReparsePoint -ErrorAction Stop | Select-Object -First 1) { throw 'Cleanup tree contains a reparse point' }
    Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Stop
}
