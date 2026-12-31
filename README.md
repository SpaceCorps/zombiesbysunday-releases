# Zombies by Sunday release distribution

The game is in development. See https://zombiesbysunday.com/. This public repository contains only public release metadata and workflow tooling. It is not a paid-game download endpoint.

## Paid release boundary

**Never upload a playable build of the paid game, installer, archive, debug symbols, source, private art, build log or cache to this public repository or its Actions artifacts.** A direct download requires Hangar/Stripe entitlement enforcement in private storage. A deliberately free demo would need its own separately approved policy and is not covered here. GitHub public release source archives contain only this public workflow repository.

A signed build and standalone test must happen in a trusted, authorized producer. Verify the pinned private source and art commits, the signed Space3D SDK, the native test suite, Authenticode publisher and certificate pin, and install/play without Steam. Keep all evidence private. The manifest declares checks that must have actually happened; a manifest alone is not proof. Only a sanitized checksum/provenance manifest whose disclosure has been approved may be public. Schema 2 publishes the SHA-256 of a separately approved private receipt instead of raw private source/art revision IDs. The receipt must contain both exact Git SHAs, signed SDK archive/manifest digests, installer checksum and publisher/certificate pin, native/standalone evidence, and actual entitlement/refund-revocation result. The public verifier checks shape and approved digest only, not the truth of those private statements. The paid package itself stays in approved private storage/Hangar, with an entitlement check before every download. Metadata accepts up to a 5 GiB private installer (the private single-object policy), not a 5 GiB public asset. Larger packages require a separately reviewed multipart private-delivery policy.

## Metadata-only publication (disabled)

1. Separately approve the signed paid artifact and its private delivery, and review the public manifest against release-manifest.schema.json. Calculate the SHA-256 independently. Never upload the binary here.
2. Create a draft release tag vMAJOR.MINOR.PATCH with **exactly one** asset, release-manifest.json. Do not include an installer or release archive. No private source/art identifiers, object URLs, credentials or logs belong in the public document. If any private receipt or acceptance gate is unavailable, do not produce schema 2 metadata.
3. Run **Verify paid release metadata** manually on main with the tag and approved manifest SHA-256. It rejects a binary or extra asset.
4. To publish metadata, use a protected release-publication environment with designated required reviewers, prevention of self-review if available, branch restriction to main and branch protection. Verify protections before setting its ENABLE_PUBLICATION=true variable. If required reviewers are unavailable, leave automated publication disabled. After explicit approval, trigger **Publish approved release metadata** with the independently approved tag/digest. It verifies metadata and rechecks the draft asset identity immediately before publication; remove enablement afterward. GitHub does not provide an atomic compare-and-publish operation for release assets: restrict write access and suspend concurrent draft edits during approval/publication. Never claim these checks authorize releasing paid binaries.

No credential, environment approval, actual release or sale is enabled by this initial tooling. The standalone executable and signing key never touch public release assets. The existing SpaceCorps/play pattern builds a public/free product, and is not a paid entitlement delivery precedent.

## Tests

`python -m unittest discover -s tests -v`

The metadata verifier enforces structural integrity, exact checklist fields and checksum. It cannot confirm signing, entitlement behavior or the underlying private receipt merely from user-supplied booleans. Local binary validation is a reusable separate helper; it must only be invoked in a trusted private delivery job plus Authenticode verification. Standard GitHub-hosted runner compute in public repositories is free under [GitHub billing](https://docs.github.com/en/actions/concepts/billing-and-usage). See [security hardening](https://docs.github.com/en/actions/reference/security/secure-use) and [deployment environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/managing-environments-for-deployment).
