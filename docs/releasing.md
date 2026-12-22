# Releasing

CI (`.github/workflows/ci.yml`) runs `make lint`, `make test`, `make test-strict` (the tests again on a one-thread concurrency pool, so code that blocks a pool thread hangs deterministically, D65) and a Release `make app` on every push to `main` that changes more than the website in `site/`. `gh workflow run CI` reruns it without a commit. The release workflow (`.github/workflows/release.yml`) runs for every pushed `vX.Y.Z` tag: it checks that the tag equals `MARKETING_VERSION` in `project.yml` and `EMinorVersion.current`, runs the same four targets, and publishes a GitHub release with `EMinor-X.Y.Z.zip` and `EMinor-X.Y.Z.zip.sha256`. The release notes are the commit subjects since the previous tag. Both run on the `xcode-27` runner with Xcode 27.2 ([D62](decisions.md#d62-ci-and-releases-run-on-github-actions)).

To release, bump `MARKETING_VERSION` and `EMinorVersion.current` to the same version and add the version's section to [CHANGELOG.md](../CHANGELOG.md) (user-visible changes since the previous tag, grouped as Added, Changed and Fixed) in a `chore: release X.Y.Z` commit on `main`, then tag and push:

```sh
git tag vX.Y.Z && git push origin main vX.Y.Z
```

A tag that does not match both values fails before any build. To redo a failed release, delete the tag (and the release if it was created) and tag again.

Installing a release is described in the repository [README](../README.md#install).
