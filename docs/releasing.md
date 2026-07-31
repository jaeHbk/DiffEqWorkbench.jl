# Release process

DiffEqWorkbench releases use semantic versions and annotated Git tags. Release
artifacts are built on the target operating system by
`.github/workflows/release.yml`.

## Prepare

1. Confirm that the public repository URL and private vulnerability reporting
   form are reachable.
2. Update `Project.toml`, `app/Project.toml`, `CITATION.cff`, `README.md`, and
   `CHANGELOG.md` to the same version and release date.
3. Instantiate the app and packaging environments with Julia 1.10.11. Commit
   both manifests and confirm that instantiation leaves the tree unchanged.
4. Run `julia +1.10.11 --project=. -e 'using Pkg; Pkg.test()'`.
5. Inspect the headless UI snapshot for clipping, overlap, and model/plot
   consistency.
6. Build one local application bundle, run its executable with
   `--smoke-test`, and manually launch the native window.
7. Confirm `git diff --check` passes and every intended new file is tracked.
8. Commit the release and require a clean working tree.

## Publish

1. Create an annotated `vX.Y.Z` tag on the release commit.
2. Push the release commit and tag.
3. Wait for the CI and release workflows to pass on every target.
4. Verify the GitHub release contains Linux, macOS, and Windows archives plus
   `SHA256SUMS`.
5. Download one archive, verify its checksum, extract it outside the checkout,
   and run its packaged executable with `--smoke-test`.

If any target fails, fix it in a new commit, delete the unpublished local tag,
and restart the checklist. Never move a published release tag.
