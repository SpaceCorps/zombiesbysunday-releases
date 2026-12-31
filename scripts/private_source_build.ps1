#Requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('FetchSource','Compile','FetchArt','Attach','Pack','Upload','Check')][string]$Phase)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'private_source_policy.ps1')
function Assert-ApprovedRefs {
    if ($env:SOURCE_BUILD_ENABLED -cne 'true' -or $env:PRIVATE_UPLOAD_ENABLED -cne 'true') { throw 'Private build or private upload not enabled' }
    foreach ($sha in @($env:SOURCE_SHA,$env:ART_SHA,$env:APPROVED_SOURCE_SHA,$env:APPROVED_ART_SHA)) {
        if ($sha -cnotmatch '^[a-f0-9]{40}$') { throw 'Expected immutable approved revision' }
    }
    if ($env:SOURCE_SHA -cne $env:APPROVED_SOURCE_SHA -or $env:ART_SHA -cne $env:APPROVED_ART_SHA) { throw 'Unapproved revision' }
    foreach ($bytes in @($env:APPROVED_RUNTIME_ART_BYTES,$env:APPROVED_SOURCE_BYTES)) {
        if ($bytes -cnotmatch '^[1-9][0-9]{0,11}$') { throw 'Approved tracked checkout size required' }
    }
}
function Get-ApprovedBudget {
    Get-ReleasePhaseBudget ([long]$env:APPROVED_SOURCE_BYTES) ([long]$env:APPROVED_RUNTIME_ART_BYTES)
}
if ($Phase -eq 'Check') { Assert-ApprovedRefs; if ($env:FIXTURE_FREE_BYTES) { Assert-AvailableCapacity ([long]$env:FIXTURE_FREE_BYTES) (Get-ApprovedBudget).peak }; return }
if ($env:GITHUB_REPOSITORY -cne 'SpaceCorps/zombiesbysunday-releases' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Unexpected execution environment' }
$dir=Join-Path $env:RUNNER_TEMP 'private-windows-candidate'
$source=Join-Path $dir 'game'
$art=Join-Path $dir 'art'
$archive=Join-Path $dir 'candidate.zip'
$state=Join-Path $dir 'build-state'
$stage=Join-Path $state 'stage'
function Assert-TrackedBytes([string]$Checkout,[long]$Approved,[string[]]$Paths=@()) {
    $args=@('-C',$Checkout,'ls-tree','-r','-l','HEAD')
    if ($Paths.Count -gt 0) { $args+=@('--')+$Paths }
    $entries=git @args
    if ($LASTEXITCODE -ne 0) { throw 'Cannot measure exact tracked checkout' }
    $bytes=[long]0
    foreach ($entry in $entries) {
        if ($entry -cnotmatch '^\d+ blob [a-f0-9]+\s+(\d+)\s') { throw 'Unsupported non-blob checkout entry' }
        $bytes += [long]$Matches[1]
    }
    if ($bytes -ne $Approved) { throw 'Approved tracked checkout size differs; require renewed independent approval' }
}
function Fetch-Exact([string]$Repository,[string]$Revision,[string]$Destination,[switch]$RuntimeArtOnly) {
    if ($Repository -cnotin @('SpaceCorps/outbreak','SpaceCorps/outbreak-art') -or $Revision -cnotmatch '^[a-f0-9]{40}$') { throw 'Unexpected repository or ref' }
    git init --quiet $Destination *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Checkout initialization failed' }
    if ($RuntimeArtOnly) {
        if ($Repository -cne 'SpaceCorps/outbreak-art') { throw 'Unexpected sparse checkout target' }
        # Only the four runtime asset trees are materialized. GitHub supports partial clone; no authoring sources in the worktree.
        git -C $Destination remote add origin "https://github.com/$Repository.git" *> $null
        if ($LASTEXITCODE -ne 0) { throw 'Art remote initialization failed' }
        git -C $Destination config remote.origin.promisor true
        if ($LASTEXITCODE -ne 0) { throw 'Art partial checkout setup failed' }
        git -C $Destination config remote.origin.partialclonefilter blob:none
        if ($LASTEXITCODE -ne 0) { throw 'Art partial checkout setup failed' }
        git -C $Destination -c credential.helper= -c core.hooksPath=NUL fetch --quiet --depth=1 --no-tags --filter=blob:none origin $Revision *> $null
        if ($LASTEXITCODE -ne 0) { throw 'Pinned art fetch failed' }
        git -C $Destination sparse-checkout set --no-cone /models/ /surfaces/ /decals/ /sounds/ *> $null
        if ($LASTEXITCODE -ne 0) { throw 'Runtime-only art selection failed' }
    } else {
        git -C $Destination -c credential.helper= -c core.hooksPath=NUL fetch --quiet --depth=1 --no-tags "https://github.com/$Repository.git" $Revision *> $null
        if ($LASTEXITCODE -ne 0) { throw 'Pinned source fetch failed' }
    }
    git -C $Destination -c core.hooksPath=NUL checkout --quiet --detach FETCH_HEAD *> $null
    if ($LASTEXITCODE -ne 0) { throw 'Pinned checkout failed' }
    $actual=(git -C $Destination rev-parse HEAD 2>$null)
    if ($LASTEXITCODE -ne 0 -or $actual -cne $Revision) { throw 'Pinned checkout hash mismatch' }
    if ($RuntimeArtOnly -and (Test-Path -LiteralPath (Join-Path $Destination 'sources'))) { throw 'Unexpected authoring source checkout' }
}
function Get-FreeBytes {
    ([IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:RUNNER_TEMP))).AvailableFreeSpace
}
function Assert-JobOwned {
    Assert-OwnedReleaseRoot $dir $env:RUNNER_TEMP $env:GITHUB_RUN_ID $env:GITHUB_RUN_ATTEMPT $env:SOURCE_SHA $env:ART_SHA | Out-Null
}
function Remove-JobChild([string]$Child) {
    Remove-OwnedReleaseChild $dir $env:RUNNER_TEMP $env:GITHUB_RUN_ID $env:GITHUB_RUN_ATTEMPT $env:SOURCE_SHA $env:ART_SHA $Child
}
function Fetch-WithScopedToken([string]$Repository,[string]$Revision,[string]$Destination,[switch]$RuntimeArtOnly) {
    if ([string]::IsNullOrWhiteSpace($env:SOURCE_READ_TOKEN)) { throw 'Scoped source-read credential unavailable' }
    $env:GIT_TERMINAL_PROMPT='0';$env:GIT_LFS_SKIP_SMUDGE='1'
    $env:GIT_CONFIG_COUNT='1';$env:GIT_CONFIG_KEY_0='http.https://github.com/.extraheader'
    $env:GIT_CONFIG_VALUE_0='Authorization: Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('x-access-token:'+$env:SOURCE_READ_TOKEN))
    try { Fetch-Exact $Repository $Revision $Destination -RuntimeArtOnly:$RuntimeArtOnly }
    finally { Remove-Item Env:GIT_CONFIG_COUNT,Env:GIT_CONFIG_KEY_0,Env:GIT_CONFIG_VALUE_0,Env:SOURCE_READ_TOKEN -ErrorAction SilentlyContinue }
}
function Invoke-PrivateProducer([string]$ProducerPhase,[switch]$MoveArt) {
    $actual=git -C $source rev-parse HEAD
    if ($LASTEXITCODE -ne 0 -or $actual -cne $env:SOURCE_SHA) { throw 'Private producer revision changed' }
    $dirty=git -C $source status --porcelain --untracked-files=all
    if ($LASTEXITCODE -ne 0 -or $dirty) { throw 'Private producer checkout changed' }
    $script=Join-Path $source 'scripts/release/build_windows_candidate.ps1'
    if (!(Test-Path -LiteralPath $script -PathType Leaf)) { throw 'Approved release packager not in source revision' }
    try {
        & $script -Phase $ProducerPhase -ArtRoot $art -OutputZip $archive -StateRoot $state -SourceSha $env:SOURCE_SHA -ArtSha $env:ART_SHA -MoveArt:$MoveArt *> (Join-Path $dir ('private-'+$ProducerPhase+'.log'))
    } catch { throw 'Private candidate phase failed; inspect privately on a trusted Windows producer' }
}
function Measure-StageBytes {
    if (!(Test-Path -LiteralPath $stage -PathType Container)) { throw 'Missing staged runtime' }
    if (Get-ChildItem -LiteralPath $stage -Force -Recurse -Attributes ReparsePoint | Select-Object -First 1) { throw 'Staged runtime contains a reparse point' }
    $size=(Get-ChildItem -LiteralPath $stage -Force -Recurse -File | Measure-Object -Property Length -Sum).Sum
    return [long]$size
}
switch ($Phase) {
    FetchSource {
        Assert-ApprovedRefs
        Assert-AvailableCapacity (Get-FreeBytes) (Get-ApprovedBudget).peak
        if (Test-Path -LiteralPath $dir) { throw 'Candidate workspace already exists' }
        New-Item -ItemType Directory -Path $dir | Out-Null
        $marker=[ordered]@{run_id=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;source_sha=$env:SOURCE_SHA;art_sha=$env:ART_SHA}
        [IO.File]::WriteAllText((Join-Path $dir 'owned-job.json'),($marker|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
        Assert-JobOwned
        Fetch-WithScopedToken 'SpaceCorps/outbreak' $env:SOURCE_SHA $source
        Assert-TrackedBytes $source ([long]$env:APPROVED_SOURCE_BYTES)
        Write-Output 'Approved private source revision checked out; art not fetched.'
    }
    Compile {
        Assert-ApprovedRefs;Assert-JobOwned
        Assert-AvailableCapacity (Get-FreeBytes) (13GB)
        # All caches are job-owned, on the same temp volume; no global or shared target can be discarded.
        $env:CARGO_TARGET_DIR=Join-Path $dir 'cargo-target';$env:CARGO_HOME=Join-Path $dir 'cargo-home'
        $env:CARGO_INCREMENTAL='0';$env:CARGO_PROFILE_OB_DEV_DEBUG='0';$env:CARGO_PROFILE_OB_DEV_INCREMENTAL='false';$env:CARGO_PROFILE_OB_RELEASE_DEBUG='0'
        $env:CARGO_BUILD_JOBS='4'
        Remove-Item Env:SPACE3D_SDK,Env:OUTBREAK_ART,Env:OUTBREAK_BEASTS,Env:OUTBREAK_HANDWORK -ErrorAction SilentlyContinue
        Invoke-PrivateProducer 'Compile'
        Invoke-PrivateProducer 'VerifyRuntime'
        if ((Measure-StageBytes) -gt 512MB) { throw 'Runtime exceeds preapproved size allowance' }
        foreach ($child in @('cargo-target','cargo-home','space3d')) { Remove-JobChild $child }
        Write-Output 'Private SDK/client checks completed; verified runtime retained, owned build caches discarded.'
    }
    FetchArt {
        Assert-ApprovedRefs;Assert-JobOwned
        Invoke-PrivateProducer 'VerifyRuntime'
        Assert-AvailableCapacity (Get-FreeBytes) (Get-ApprovedBudget).fetch_art_free
        Fetch-WithScopedToken 'SpaceCorps/outbreak-art' $env:ART_SHA $art -RuntimeArtOnly
        Assert-TrackedBytes $art ([long]$env:APPROVED_RUNTIME_ART_BYTES) @('models','surfaces','decals','sounds')
        Write-Output 'Approved runtime-only art checked out after build cleanup.'
    }
    Attach {
        Assert-JobOwned
        Invoke-PrivateProducer 'Attach' -MoveArt
        Invoke-PrivateProducer 'VerifyRuntime'
        foreach ($folder in @('models','surfaces','decals','sounds')) {
            if (!(Test-Path -LiteralPath (Join-Path (Join-Path $stage 'assets') $folder) -PathType Container) -or (Test-Path -LiteralPath (Join-Path $art $folder))) { throw 'Runtime-only directory rename was not completed' }
        }
        if (!(Test-Path -LiteralPath (Join-Path $state 'art-receipt.json') -PathType Leaf)) { throw 'Missing art attachment receipt' }
        Remove-JobChild 'art'
        Write-Output 'Runtime art moved once into stage; owned art checkout and git objects discarded.'
    }
    Pack {
        Assert-JobOwned
        Assert-AvailableCapacity (Get-FreeBytes) ([long][Math]::Ceiling(1.02*(Measure-StageBytes))+512MB)
        Invoke-PrivateProducer 'Pack'
        if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw 'Private candidate not produced' }
        Write-Output 'Private candidate packaged; no public artifact.'
    }
    Upload {
        Assert-JobOwned
        if ($env:PRIVATE_UPLOAD_ENABLED -cne 'true') { throw 'Private upload disabled' }
        if ([string]::IsNullOrWhiteSpace($env:PRIVATE_UPLOAD_HOST) -or [string]::IsNullOrWhiteSpace($env:PRIVATE_UPLOAD_PATH) -or [string]::IsNullOrWhiteSpace($env:PRIVATE_UPLOAD_URL)) { throw 'Approved private storage not configured' }
        try { $uri=[Uri]$env:PRIVATE_UPLOAD_URL } catch { throw 'Invalid upload destination' }
        if (!$uri.IsAbsoluteUri -or $uri.Scheme -cne 'https' -or $uri.Host -cne $env:PRIVATE_UPLOAD_HOST -or $uri.AbsolutePath -cne $env:PRIVATE_UPLOAD_PATH -or $uri.UserInfo -or $uri.Fragment -or !$uri.IsDefaultPort) { throw 'Destination outside approved private storage scope' }
        if ($uri.Host -match '(^|\.)(github\.com|githubusercontent\.com|github\.io)$') { throw 'GitHub public upload forbidden' }
        if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw 'Missing candidate' }
        $size=(Get-Item -LiteralPath $archive).Length
        if ($size -le 0 -or $size -gt 5GB) { throw 'Candidate outside single-upload size policy' }
        $hex=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash
        $sha=[Convert]::ToBase64String([Convert]::FromHexString($hex))
        # One-time PUT to a pre-approved private object with a storage-enforced checksum; no redirects.
        try {
            $response=Invoke-WebRequest -Method Put -Uri $uri -InFile $archive -ContentType 'application/zip' -MaximumRedirection 0 -Headers @{'x-amz-checksum-sha256'=$sha} -TimeoutSec 1800 -ErrorAction Stop
            $received=@($response.Headers['x-amz-checksum-sha256'])
            if ($response.StatusCode -notin @(200,201) -or $received.Count -ne 1 -or $received[0] -cne $sha) { throw 'Storage receipt mismatch' }
        } catch { throw 'Private transfer failed or integrity receipt unavailable; verify the approved private object out of band' }
        Write-Output 'Private object storage confirmed exact candidate checksum.'
    }
}
