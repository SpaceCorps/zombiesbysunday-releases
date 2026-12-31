# Private source build on public standard Windows runner (disabled)

This optional workflow uses GitHub's standard hosted Windows runner for compute in the public workflow repository, analogous to the SpaceCorps/play pattern, **but never uses public GitHub Releases/Actions artifacts for the paid game**. It is not activated and has never received private code or credentials. Public repo source contains only generic orchestration and a path to the separately reviewed private producer script.

## Required independent approval before any first run

- The private source packager must be reviewed/merged in the private game repo. Approve both exact 40-character commit IDs (game and art). The Windows native SDK is downloaded from the public Space3D repo and validated by the pinned private build/installer scripts; no Space3D private credential is required.
- Provision a short-lived fine-grained read-only credential (Contents read + Metadata read) limited **only** to SpaceCorps/outbreak and SpaceCorps/outbreak-art. Actual desktop art is required to ship the complete game; only those two repositories are needed. Do not grant organization-wide access or write access, or reuse play's token. Store only in the protected private-source-build environment's SOURCE_READ_TOKEN secret. This step requires explicit approval to expose those two approved private checkout trees to GitHub's hosted ephemeral runner serving the public repo. Private source code authors and workflow reviewers must be trusted; suppressing logs is not a security sandbox.
- Configure protected environment `private-source-build` on this public repository, designated required reviewers, prevention of self-review (if supported), branch restriction main, protected workflows/branch. Configure `APPROVED_SOURCE_SHA` and `APPROVED_ART_SHA` exactly; do not enable anything until reviewed source revisions and workflow commits are approved. If protected environment approval cannot be enforced, do not enable.
- Approve private S3-compatible object storage under company control. It must not be public, have no public read grants and not be served by a public CDN. A single PUT-only expiring presigned URL to one new private candidate object is needed; no bucket-wide access or read/list permission. Set environment secret `PRIVATE_UPLOAD_URL`, vars `PRIVATE_UPLOAD_HOST` and `PRIVATE_UPLOAD_PATH` to the exact approved hostname and object path. The endpoint must support SHA-256 checksum headers and return the same SHA-256 checksum in the receipt. Do not use GitHub release or Actions artifact URLs (even draft) in this public repo for the paid game. Confirm exact destination access controls and storage costs separately before approving any upload.
- Only then set protected environment vars `SOURCE_BUILD_ENABLED=true`, `PRIVATE_UPLOAD_ENABLED=true`, dispatch manually from main with the two approved SHAs, and approve environment deployment. Verify the run and private object out of band. Revoke the source token, expire upload URL and disable vars after run. No artifact or cache is uploaded by Actions, no runner logs or source archives are emitted.
- Keep ordinary private Windows CI until this approved release-only path is actually verified. The private packager runs its same mandatory Windows SDK gate plus optimized native build and standalone headless smoke. Then remove ordinary Windows job with a separate reviewed private PR, not this public change.

The candidate is intentionally unsigned. It is **not the paid release**. On a private trusted producer, create a signed installer, verify Authenticode and certificate pin, independently test install/launch without Steam, and privately stage with Hangar entitlement-protected download. Stripe paid status, idempotent entitlements, refunds/disputes and secure download are mandatory release gates. Public GitHub may publish only reviewed metadata; do not bypass purchase.

## Test locally without access

```powershell
./tests/test_source_policy.ps1
```

Actual Windows compile and object transfer were not run during development. Any future build on a public hosted runner must be manually authorized, using the exact reviewed workflow/commits and protected access above. Invalid input or missing config fails closed before touching private source.
