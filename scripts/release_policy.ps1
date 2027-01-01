# Pure release metadata shape/identity checks, without downloads or GitHub mutation.
function Get-MetadataAssetIdentity([object]$Release,[string]$Tag,[string]$ApprovedHash) {
    if ($Release.isDraft -cne $true -or $Release.tagName -cne $Tag) { throw 'Expected existing exact draft release' }
    $assets=@($Release.assets)
    if ($assets.Count -ne 1 -or $assets[0].name -cne 'release-manifest.json') { throw 'Paid release metadata only: binary or extra asset forbidden' }
    $asset=$assets[0]
    if (($asset.size -isnot [long] -and $asset.size -isnot [int]) -or $asset.size -lt 1 -or $asset.size -gt 8192) { throw 'Manifest outside size limit' }
    if ([string]::IsNullOrWhiteSpace([string]$asset.id) -or [string]::IsNullOrWhiteSpace([string]$asset.updatedAt)) { throw 'Missing release asset identity' }
    if ($ApprovedHash -cnotmatch '^[a-f0-9]{64}$' -or $asset.state -cne 'uploaded' -or $asset.digest -cne ('sha256:'+$ApprovedHash)) { throw 'Missing or mismatched GitHub asset digest' }
    # Identity and timestamp change if an asset is replaced after the independent review.
    return [string]::Join('|',@([string]$asset.id,[string]$asset.size,[string]$asset.updatedAt,[string]$asset.digest))
}
# The release text has to be patch-notes/VERSION/notes.md of main. GitHub's edit form changes line ends and the last one; nothing else may differ.
# The name is public too. Compared ordinal: -ceq overlooks invisible characters.
function Assert-ReleaseText([object]$Release,[string]$Tag,[string]$Notes) {
    if (![string]::Equals([string]$Release.name,'Zombies by Sunday '+$Tag.Substring(1),[StringComparison]::Ordinal)) { throw 'Release name is not the one of this version' }
    $texts=@(@([string]$Release.body,$Notes)|ForEach-Object {$_.Replace("`r`n","`n").TrimEnd("`n")})
    if ([string]::IsNullOrWhiteSpace($texts[1]) -or ![string]::Equals($texts[0],$texts[1],[StringComparison]::Ordinal)) { throw 'Release text is not the reviewed patch notes of this version' }
}
