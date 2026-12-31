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
