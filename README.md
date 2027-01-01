# Zombies by Sunday release distribution

The game is in development. See https://zombiesbysunday.com/. This public repository contains only public release metadata, patch notes and workflow tooling. It is not a paid-game download endpoint.

## Paid release boundary

**Never upload a playable build of the paid game, installer, archive, debug symbols, source, private art, build log or cache to this public repository or its Actions artifacts.** A direct download requires Hangar/Stripe entitlement enforcement in private storage. A deliberately free demo would need its own separately approved policy and is not covered here. GitHub public release source archives contain only this public workflow repository.

A signed build and standalone test must happen in a trusted, authorized producer. Verify the pinned private source and art commits, the signed Space3D SDK, the native test suite, Authenticode publisher and certificate pin, and install/play without Steam. Keep all evidence private. The manifest declares checks that must have actually happened; a manifest alone is not proof. Only a sanitized checksum/provenance manifest whose disclosure has been approved may be public. Schema 2 publishes the SHA-256 of a separately approved private receipt instead of raw private source/art revision IDs. The receipt must contain both exact Git SHAs, signed SDK archive/manifest digests, installer checksum and publisher/certificate pin, native/standalone evidence, and actual entitlement/refund-revocation result. The public verifier checks shape and approved digest only, not the truth of those private statements. The paid package itself stays in approved private storage/Hangar, with an entitlement check before every download. Metadata accepts up to a 5 GiB private installer (the private single-object policy), not a 5 GiB public asset. Larger packages require a separately reviewed multipart private-delivery policy.

## Metadata-only publication (disabled)

1. Separately approve the signed paid artifact and its private delivery, and review the public manifest against release-manifest.schema.json. Calculate the SHA-256 independently. Never upload the binary here.
2. Give the draft release vMAJOR.MINOR.PATCH that holds the patch notes (see below) **exactly one** asset, release-manifest.json. Do not include an installer or release archive. No private source/art identifiers, object URLs, credentials or logs belong in the public document. If any private receipt or acceptance gate is unavailable, do not produce schema 2 metadata.
3. Run **Verify paid release metadata** manually on main with the tag and approved manifest SHA-256. It rejects a binary or extra asset.
4. To publish metadata, use a protected release-publication environment with designated required reviewers, prevention of self-review if available, branch restriction to main and branch protection. Verify protections before setting its ENABLE_PUBLICATION=true variable. If required reviewers are unavailable, leave automated publication disabled. After explicit approval, trigger **Publish approved release metadata** with the independently approved tag/digest. It verifies metadata and rechecks the draft asset identity immediately before publication; remove enablement afterward. GitHub does not provide an atomic compare-and-publish operation for release assets: restrict write access and suspend concurrent draft edits during approval/publication. Never claim these checks authorize releasing paid binaries.

No credential, environment approval, actual release or sale is enabled by this initial tooling. The standalone executable and signing key never touch public release assets. The existing SpaceCorps/play pattern builds a public/free product, and is not a paid entitlement delivery precedent.

## Patch notes

Every release has patch notes, and none is published without them. Whoever makes a change writes its line in the private game repository, in English and Swedish: `KIND | AREA | English sentence. | Swedish sentence.` in `news/next/NAME.txt`, one file for each piece of work. The kinds and areas stand in scripts/patch_notes.py, a made-up example in tests/news-example, and what comes out of it in tests/notes-example. No workflow fetches the lines: the notes are made on the trusted PC and reviewed here.

1. A release moves the lines to `news/VERSION`. On the trusted PC, `python scripts/patch_notes.py make --news GAME/news/VERSION --version VERSION --date YYYY-MM-DD --out patch-notes` checks them and writes `patch-notes/VERSION/`. GAME is the folder of the game repository, the date is the day of the release. `python scripts/patch_notes.py check GAME/news/next` says at any time what is wrong so far and writes nothing.
2. Open a pull request with that folder. **A branch here is public as soon as it is pushed**: wait until the owner has approved showing that version.
3. After the merge, run **Draft patch notes** on main with the version. It checks the folder again and makes or renews the draft release vVERSION with notes.md as its text. It never publishes and never touches an asset. Run it once more if a workflow file in main has changed since then: GitHub lets no workflow publish from a commit whose workflow files differ from main.
4. Add the approved manifest and go on as above. Verification and publication refuse a release that is not called "Zombies by Sunday VERSION" or whose text is not exactly notes.md of its version in main. To change a word, change the line and make the notes again; do not edit the draft.

What `make` and `check` refuse, by file and line: an unknown kind or area, a missing translation, more than 180 characters, no end mark, a list mark or a small letter in front, the same sentence twice, no title, no big line or more than six, links to other sites, markup, @names, paths, files, commit and build numbers and words like "commit". In the lines they also refuse every word in `news/forbidden_words.txt` of the game repository, and without that list nothing passes; it is private, never copy it here. Whether a sentence is true, only a reader can say.

By hand, once the release is out: steam-en.txt and steam-sv.txt go into the event editor of Steamworks (event type "Small Update / Patch Notes"), which has a field each for title, summary and text in every language. Take the tick out of "Use visual editor" before you paste the text, or players see its tags. discord.txt goes into the news channel. notes.json is for the website and the game.

## Tests

`python -m unittest discover -s tests -v`

The metadata verifier enforces structural integrity, exact checklist fields and checksum. It cannot confirm signing, entitlement behavior or the underlying private receipt merely from user-supplied booleans. Local binary validation is a reusable separate helper; it must only be invoked in a trusted private delivery job plus Authenticode verification. Standard GitHub-hosted runner compute in public repositories is free under [GitHub billing](https://docs.github.com/en/actions/concepts/billing-and-usage). See [security hardening](https://docs.github.com/en/actions/reference/security/secure-use) and [deployment environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/managing-environments-for-deployment).
