# Zombies by Sunday release distribution

The game is in development. This repository contains only public release-verification tooling; there are no downloadable releases yet. See https://zombiesbysunday.com/ for the game.

## Release boundary

Game source, proprietary art, dependencies, debugging symbols, compiler output and signing credentials stay in their private trusted build environment. This project deliberately has no private-repository token, GitHub App key, signing key, self-hosted runner, public PR build or private source checkout. Public GitHub-hosted Windows runners validate only the final authorized distribution binary. Standard hosted runner compute in a public repo is free under GitHub's published billing rules; storage and other resources may differ.

Before preparing a release, a maintainer must separately authorize the exact immutable source commit in the private repository, run its normal Linux/browser/macOS checks and the Windows SDK gate (installer verification, shared Rust types, pinned SDK linkage and native tests), build the standalone Windows installer, perform install/launch smoke testing without Steam, and sign it with the approved release code-signing certificate. Produce the minimal manifest and calculate its SHA-256 locally, independently from GitHub. All four test assertions must actually be supported by private build records. A manifest is a declaration, not itself proof those tests ran.

No source checkout or signing takes place in this public repository. If a cloud Windows build from private source is desired, do not add a PAT to this repo without a separate approved architecture and credentials review. The existing SpaceCorps/play macOS pattern uses an authorized source token and suppressed build logs; this repo intentionally uses an even narrower artifact-only trust boundary.

## Maintainer runbook (not activated)

1. Reserve a tag matching `vMAJOR.MINOR.PATCH`. Create a draft release targeting the reviewed commit of this **workflow-only** repo. Do not publish and do not upload source archives, logs, SDK source, unreviewed content or extra assets. GitHub's automatic source archives describe this public workflow repo only.
2. Upload exactly two approved files: `zombiesbysunday-windows-x64.exe` (or `.msi`) and `release-manifest.json`. No ZIPs or additional files. The final installer must have a valid Authenticode signature and the expected publisher cert. Use the supplied schema/manifest validator; the source commit is a 40-character lower-case SHA-1, not a branch or mutable tag. Manually calculate the manifest SHA-256. Review all metadata for disclosure before uploading even to a draft.
3. In repository variables, set `RELEASE_SIGNER_SHA256` to the independently verified SHA-256 of the approved publisher certificate's DER bytes. Set the restricted `release-publication` environment with designated required reviewers (prevent self-review where available), tag/branch restrictions to main, and ensure the default branch is protected. Verify these protections in GitHub settings. Do not set `ENABLE_PUBLICATION=true` yet. If required reviewer support is unavailable, do not enable automated publication; publish manually only after the same approvals.
4. Trigger **Verify Windows release candidate** manually on main, with the exact release tag and independent manifest SHA-256. This runs on GitHub-hosted Windows only; it checks the draft asset allowlist, source SHA format, manifest hash, exact installer size/hash, Authenticode validity and publisher cert pin. No artifact upload or cache.
5. A second maintainer reviews the candidate. Only after explicit release approval, configure environment-scoped `ENABLE_PUBLICATION=true` in the protected `release-publication` environment, with designated reviewers. Trigger **Publish approved Windows release** with the independently approved tag/manifest hash. It repeats every check after the gate and publishes the existing draft. Disallow edits to approved draft assets between verification and publication (only release managers should have write access). Disable enablement after use. This workflow does not generate tags or binaries or enable paid sales; Steam/Store entitlements are separate.
6. Confirm published digest and public download. If checks fail, keep unpublished, fix in the private build environment and repeat with a new approved candidate. Do not rerun with private build logs in public Actions.

See [GitHub billing](https://docs.github.com/en/actions/concepts/billing-and-usage), [security hardening](https://docs.github.com/en/actions/reference/security/secure-use), and [deployment environments](https://docs.github.com/en/actions/deployment/targeting-different-environments/managing-environments-for-deployment). No publication permission or credential is configured by this initial change.

## Local verification

```sh
python -m unittest discover -s tests -v
```

The Python checks only structural integrity and checksum. The Windows workflow additionally enforces platform trust/signature validity and an approved certificate pin.
