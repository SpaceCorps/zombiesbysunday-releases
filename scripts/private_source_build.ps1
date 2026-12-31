#Requires -Version 7.2
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('Fetch','Build','Upload','Check')][string]$Phase)
$ErrorActionPreference='Stop'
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
function Assert-DiskBudget([long]$Available) {
    # Conservative reserve for git objects + checkout, staged runtime files, one ZIP and Rust/SDK build.
    $required=4*[long]$env:APPROVED_RUNTIME_ART_BYTES+2*[long]$env:APPROVED_SOURCE_BYTES+12GB
    if ($Available -lt $required) { throw 'Insufficient disk for measured private checkout and candidate build; do not activate this runner' }
}
if ($Phase -eq 'Check') { Assert-ApprovedRefs; if ($env:FIXTURE_FREE_BYTES) { Assert-DiskBudget ([long]$env:FIXTURE_FREE_BYTES) }; return }
if ($env:GITHUB_REPOSITORY -cne 'SpaceCorps/zombiesbysunday-releases' -or $env:GITHUB_REF -cne 'refs/heads/main' -or $env:GITHUB_EVENT_NAME -cne 'workflow_dispatch' -or $env:RUNNER_ENVIRONMENT -cne 'github-hosted') { throw 'Unexpected execution environment' }
$dir=Join-Path $env:RUNNER_TEMP 'private-windows-candidate'
$source=Join-Path $dir 'game'
$art=Join-Path $dir 'art'
$archive=Join-Path $dir 'candidate.zip'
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
switch ($Phase) {
    Fetch {
        Assert-ApprovedRefs
        $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($env:RUNNER_TEMP))
        Assert-DiskBudget $drive.AvailableFreeSpace
        if ([string]::IsNullOrWhiteSpace($env:SOURCE_READ_TOKEN)) { throw 'Scoped source-read credential unavailable' }
        if (Test-Path -LiteralPath $dir) { throw 'Candidate workspace already exists' }
        New-Item -ItemType Directory -Path $dir | Out-Null
        $env:GIT_TERMINAL_PROMPT='0'
        $env:GIT_LFS_SKIP_SMUDGE='1'
        # Process-only header. No credentials in URL, config, git remote, output or subsequent step.
        $env:GIT_CONFIG_COUNT='1'
        $env:GIT_CONFIG_KEY_0='http.https://github.com/.extraheader'
        $env:GIT_CONFIG_VALUE_0='Authorization: Basic '+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('x-access-token:'+$env:SOURCE_READ_TOKEN))
        try {
            Fetch-Exact 'SpaceCorps/outbreak' $env:SOURCE_SHA $source
            Fetch-Exact 'SpaceCorps/outbreak-art' $env:ART_SHA $art -RuntimeArtOnly
            Assert-TrackedBytes $source ([long]$env:APPROVED_SOURCE_BYTES)
            Assert-TrackedBytes $art ([long]$env:APPROVED_RUNTIME_ART_BYTES) @('models','surfaces','decals','sounds')
        } finally {
            Remove-Item Env:GIT_CONFIG_COUNT,Env:GIT_CONFIG_KEY_0,Env:GIT_CONFIG_VALUE_0,Env:SOURCE_READ_TOKEN -ErrorAction SilentlyContinue
        }
        Write-Output 'Approved private revisions checked out.'
    }
    Build {
        if ($env:SOURCE_SHA -cnotmatch '^[a-f0-9]{40}$' -or $env:ART_SHA -cnotmatch '^[a-f0-9]{40}$') { throw 'Invalid revision' }
        if (Test-Path -LiteralPath $archive) { throw 'Candidate already exists' }
        $script=Join-Path $source 'scripts/release/build_windows_candidate.ps1'
        if (!(Test-Path -LiteralPath $script -PathType Leaf)) { throw 'Approved release packager not in source revision' }
        # The private packager performs SDK verification, native tests, build and standalone smoke.
        # All diagnostics stay on this ephemeral runner, including errors.
        try {
            & $script -ArtRoot $art -OutputZip $archive -SourceSha $env:SOURCE_SHA -ArtSha $env:ART_SHA *> (Join-Path $dir 'private-build.log')
        } catch { throw 'Private candidate build/test/package failed; inspect privately on a trusted Windows producer' }
        if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw 'Private candidate not produced' }
        Write-Output 'Private candidate built and package checks completed.'
    }
    Upload {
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
