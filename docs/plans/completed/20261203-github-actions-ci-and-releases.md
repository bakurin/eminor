# GitHub Actions CI and tag-triggered releases

## Overview

- Add a CI workflow that lints, tests and builds the Release app on every push to `main`
- Add a release workflow that, for every pushed `vX.Y.Z` tag, re-runs lint and tests, builds a Release app, and publishes a GitHub release with `EMinor-X.Y.Z.zip` and its SHA-256
- Nothing checks the build outside the maintainer's Mac today, and there is no reproducible way to produce a downloadable build
- Both workflows call the existing `make` targets, so CI and local `make check` stay one definition

## Context (from discovery)

- Repository `bakurin/eminor` is private: macOS runner minutes count 10× against the free quota, which drives the main-only trigger
- No `.github/` directory yet
- `Makefile`: `project` (XcodeGen + copies `Package.resolved`, D42), `app` (`xcodebuild` for `arch=$(uname -m)` into `build/`, product at `build/Build/Products/$(CONFIGURATION)/EMinor.app`), `test`, `lint`, `check`. On the arm64 runner the app and the bundled CLI are arm64 only
- `project.yml`: ad-hoc signing (`CODE_SIGN_IDENTITY: "-"`, D3), `MARKETING_VERSION: "0.1.0"`
- `Sources/EMinorCLIKit/EMinorVersion.swift`: `static let current = "0.1.0"` (the CLI's `--version`). `Tests/EMinorCLIKitTests/EMinorVersionTests.swift` already fails when any `MARKETING_VERSION` differs from it
- `Tests/EMinorCLIKitTests/CLITests.swift:16` hard-codes `"0.1.0\n"` for `--version`; left as is, every release bump fails `make test`
- The CLI is embedded at `EMinor.app/Contents/Helpers/eminor` (D48), so the app zip is the only artifact
- Last decision: D61; docs to touch: `docs/decisions.md`, `README.md`, `docs/README.md`, `AGENTS.md`
- Local toolchain: Xcode 27.2 (27B52), Swift 6.4.2, XcodeGen 2.49.0. Runner images (actions/runner-images, checked 2026-12-03): `macos-26` is arm64 with Xcode 26.x only; `xcode-27` (public preview, macOS 27 arm64) has `/Applications/Xcode_27.2.app` (build 27B52) but defaults to 27.1. Neither image has XcodeGen; Homebrew and `gh` are preinstalled
- Runner choice: `xcode-27` with Xcode 27.2 selected explicitly, so CI uses the same compiler and the same `swift format` as local builds; a different `swift format` can disagree with local formatting and fail `make lint`. Trade-off: the image is a public preview; if it proves unreliable, fall back to `macos-26` once Xcode 27 lands there

## Development Approach

- **testing approach**: Regular. The only Swift change is a test expectation; workflow YAML has no unit tests, so each workflow's shell logic is exercised locally under `bash -eo pipefail` (the shell the workflows use) before commit, and the workflows are verified on GitHub in Task 5
- complete each task fully before moving to the next
- small, focused commits: `test:` for the test fix, `chore:` for workflows, `docs:` for documentation
- no production Swift changes; `swift build`, `swift test` and the format lint must still pass
- local checks run in a fresh clone in a scratch directory (deleted at the end), so empty `build/` and `.build/` reproduce a runner
- **CRITICAL: update this plan file when scope changes during implementation**

## Testing Strategy

- **unit**: `versionPrintsTheVersion` compares against `EMinorVersion.current`
- **local**: in the fresh clone, `make lint test` and `make app CONFIGURATION=Release`; every workflow shell snippet under `bash -eo pipefail` (version check with passing and failing tags, packaging, release notes with and without an earlier tag)
- **remote**: the first CI run on `main`, a real `v0.1.0` release, and a mismatched tag that must fail at the version step
- **static**: `actionlint` is not installed; if the maintainer installs it, run `actionlint` on both files. Do not install it

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep plan in sync with actual work done

## Solution Overview

- Two workflows (approach A): `ci.yml` (read-only token) and `release.yml` (`contents: write`). Only first-party actions, `actions/checkout` and `actions/cache`, at their current Node 24 majors (confirm on each action's releases page while implementing); releases use the preinstalled `gh`
- Checkout never persists the token (`persist-credentials: false`); only the `gh release create` step receives `GH_TOKEN`
- The tag is the release trigger, not the version source: the maintainer bumps `MARKETING_VERSION` and `EMinorVersion.current` in a `chore: release X.Y.Z` commit, then tags it. The release workflow verifies the match first and never edits code
- The release re-runs lint and tests because a tag can point at a commit `main` never tested
- CI builds the Release configuration, the one that ships, so Release-only failures show up before tagging
- Release notes are the commit subjects since the previous `v*` tag: history is fast-forwarded without PRs, so `--generate-notes` would be empty

## Technical Details

### Shared setup (both workflows)

```yaml
defaults:
  run:
    shell: bash   # adds -o pipefail to the runner's default -e
env:
  XCODE: "27.2"
  HOMEBREW_NO_AUTO_UPDATE: "1"
```

Steps:

1. `actions/checkout` with `persist-credentials: false` (release: also `fetch-depth: 0`)
2. select Xcode: `echo "DEVELOPER_DIR=/Applications/Xcode_$XCODE.app/Contents/Developer" >> "$GITHUB_ENV"` (no `sudo xcode-select`; the Xcode version lives only in `XCODE`; the step fails with a clear error when the directory is missing)
3. `brew install xcodegen`
4. log the toolchain: `xcodebuild -version`, `swift --version`, `xcodegen --version`
5. `actions/cache` for `.build` and `build/SourcePackages`, key `spm-${{ runner.os }}-${{ runner.arch }}-xcode-${{ env.XCODE }}-${{ hashFiles('Package.resolved') }}`

### `ci.yml`

```yaml
on:
  push:
    branches: [main]
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: true
permissions:
  contents: read
jobs:
  check:
    runs-on: xcode-27
    timeout-minutes: 30
```

Steps: shared setup → `make lint` → `make test` → `make app CONFIGURATION=Release`

### `release.yml`

```yaml
on:
  push:
    tags: ['v*']
permissions:
  contents: write
jobs:
  release:
    runs-on: xcode-27
    timeout-minutes: 45
```

No concurrency group: every tag is unique. The tag reaches scripts through `env: TAG: ${{ github.ref_name }}`, never interpolated into script text.

1. checkout (shared setup step 1)
2. version check (before the toolchain setup, fails in seconds):
   - `TAG` matches `^v[0-9]+\.[0-9]+\.[0-9]+$`, else `::error::` naming the expected form
   - `VERSION=${TAG#v}`; read `MARKETING_VERSION` from `project.yml` accepting optional quotes (as `EMinorVersionTests` does) and requiring exactly one match, and `current` from `EMinorVersion.swift`; each mismatch is reported with its file and value
   - export `VERSION` to `$GITHUB_ENV`
3. shared setup steps 2–5
4. `make lint`, `make test`, `make app CONFIGURATION=Release`
5. package, with `APP=build/Build/Products/Release/EMinor.app`:
   - `codesign --verify --deep --strict "$APP"`
   - `"$APP/Contents/Helpers/eminor" --version` prints exactly `$VERSION`
   - `ditto -c -k --keepParent "$APP" dist/EMinor-$VERSION.zip`
   - `(cd dist && shasum -a 256 EMinor-$VERSION.zip > EMinor-$VERSION.zip.sha256)` so the checksum verifies with `shasum -c` next to the download
6. notes into `$RUNNER_TEMP/notes.md`:
   - `prev=$(git describe --tags --abbrev=0 --match 'v[0-9]*' "$TAG^" 2>/dev/null) || prev=`
   - with `prev`: `git log --pretty='- %s' "$prev..$TAG"`; without: the fixed line `First release`
7. `gh release create "$TAG" dist/* --title "E Minor $VERSION" --verify-tag --notes-file "$RUNNER_TEMP/notes.md"` with `GH_TOKEN: ${{ github.token }}` on this step only; fails when the release exists

## What Goes Where

- **Implementation Steps**: the test fix, workflow files, local verification of their shell logic, documentation, and the GitHub runs that prove them
- **Post-Completion**: maintainer steps and habits

## Implementation Steps

### Task 1: Take the expected CLI version from `EMinorVersion`

**Files:**

- Modify: `Tests/EMinorCLIKitTests/CLITests.swift`

- [x] change the `versionPrintsTheVersion` expectation to `"\(EMinorVersion.current)\n"` (add `@testable import EMinorCLIKit` only if the file lacks access)
- [x] confirm the test fails when the expectation is wrong (temporarily compare against a different literal) and passes with the change
- [x] run `swift build`, `swift test` and `swift format lint --strict --recursive Sources Tests App` - must pass before next task
- [x] commit `test: expect the CLI version from EMinorVersion`

### Task 2: Add the CI workflow

**Files:**

- Create: `.github/workflows/ci.yml`

- [x] write `ci.yml` per Technical Details (shared setup + `ci.yml`)
- [x] clone the repository into a scratch directory and run `make lint test` and `make app CONFIGURATION=Release` there from empty build folders
- [x] run the Xcode-selection snippet under `bash -eo pipefail` with `XCODE=27.2` and a temporary `GITHUB_ENV` file; check the line it writes
- [x] local checks pass - must pass before next task
- [x] commit `chore: run lint, tests and the app build on pushes to main`

### Task 3: Add the release workflow

**Files:**

- Create: `.github/workflows/release.yml`

- [x] write `release.yml` per Technical Details
- [x] run the version-check snippet under `bash -eo pipefail` in the fresh clone: `TAG=v0.1.0` passes; `TAG=v0.1.1` fails naming both files; `TAG=v0.1` and `TAG=v0.1.0-beta` fail on the form; a `project.yml` copy with two `MARKETING_VERSION` lines fails
- [x] run the packaging snippet against the fresh clone's Release build: `codesign` verifies, `eminor --version` matches, `shasum -c` accepts the checksum, and `ditto -x -k` of the zip into a temporary folder in the clone yields an app that passes `codesign --verify --deep --strict` and whose `Contents/Helpers/eminor --version` prints `0.1.0`. Never launch the extracted app (it would share the real config, notes folder and socket, and register a stray copy with Launch Services); delete it afterwards
- [x] run the notes snippet under `bash -eo pipefail` in the fresh clone with no earlier tag (prints `First release`, exit 0) and with two temporary local tags (prints the range)
- [x] local checks pass - must pass before next task
- [x] commit `chore: publish a GitHub release for each version tag`

### Task 4: Document CI and releasing

**Files:**

- Modify: `docs/decisions.md`
- Modify: `README.md`
- Modify: `docs/README.md`
- Modify: `AGENTS.md`

- [x] add D62 "CI and releases run on GitHub Actions":
  - decision: the two workflows and triggers, the `xcode-27` runner with Xcode 27.2 pinned, Release builds in both, the tag must equal both version values (checked by the release workflow, kept in sync by `EMinorVersionTests`), the arm64-only ad-hoc signed zip, not notarized, so D3 holds; builds follow D42's `Package.resolved` flow
  - why: 10× minutes on a private repo; tags can point anywhere; the source shows what shipped; same toolchain as local builds
  - trade-off: Apple silicon only; a browser download is quarantined; the runner image is a preview
  - rejected: CI on every push or on PRs, a Linux job, a CI-injected version, a DMG, a standalone CLI download, a universal build, `--generate-notes`, third-party actions, `macos-26` with Xcode 26.6
- [x] add a "Releasing" section to `README.md`:
  - release: bump `MARKETING_VERSION` and `EMinorVersion.current` in a `chore: release X.Y.Z` commit, then `git tag vX.Y.Z && git push origin main vX.Y.Z`
  - install (Apple silicon only): `gh release download vX.Y.Z -p 'EMinor-*'` into a temporary folder, `shasum -c EMinor-X.Y.Z.zip.sha256`, `ditto -x -k` the zip there, quit E Minor from its menu, then `rsync -a --delete <tmp>/EMinor.app/ /Applications/EMinor.app/` as `make install` does
  - a zip downloaded through a browser is quarantined: `xattr -dr com.apple.quarantine /Applications/EMinor.app` or System Settings ▸ Privacy & Security ▸ Open Anyway
- [x] add one line to `docs/README.md` "Building and running" linking to the README section
- [x] add a bullet to `AGENTS.md` "Build and test": `.github/workflows/ci.yml` runs the `make` targets on pushes to `main`, `release.yml` publishes `v*` tags, a version bump changes `MARKETING_VERSION` and `EMinorVersion.current` (`EMinorVersionTests` enforces the match)
- [x] check that every README link and anchor added resolves - must pass before next task
- [x] commit `docs: document CI and the release process`

### Task 5: Verify the workflows on GitHub

Pushing and tagging are outward-facing: confirm with the maintainer before each push.

- [x] push `main`; `gh run watch` the CI run; check the logged toolchain (Xcode 27.2 / 27B52, Swift 6.4.2, XcodeGen version noted); if a setup step fails, fix it in a separate `chore:` commit
  - toolchain logged as Xcode 27.2 (27B52), Swift 6.4.2, XcodeGen 2.49.1
- [x] push `main` again with the next commit (or re-run) and compare the cold and warm run times; drop `.build` from the cache if restoring it costs more than it saves
  - restoring the ~174 MB cache takes 10–15 s of a 7–11 minute run, so `.build` stays cached
- [x] push tag `v0.1.0`; `gh run watch` the release run
  - ⚠️ the first run failed in the tests (as did CI on the same commit); fixed in `test: give the live-server startup check a generous deadline`, the tag was moved and the second run published `v0.1.0`. `v0.2.0` was later released the same way
- [x] `gh release download v0.1.0 -p 'EMinor-*'` into the fresh clone folder, `shasum -c`, unpack, `codesign --verify --deep --strict`, `Contents/Helpers/eminor --version` prints `0.1.0`; do not launch it
  - repeated on the latest release, `v0.2.0`: checksum OK, signature verifies, the bundled `eminor --version` prints `0.2.0`, the app is arm64
- [x] push a mismatched tag `v0.1.1` on the same commit; confirm the run fails at the version step within a minute and names both files
  - ➕ not pushed: the repository became public (D63), and a throwaway tag there notifies watchers. Verified instead by running the workflow's version-check step under `bash -eo pipefail` on `main` at 0.2.0: `v0.2.0` passes, `v0.2.1` fails naming both files, `v0.2` and `v0.2.0-beta` fail on the form
- [x] after confirmation, delete the mismatched tag: `git push --delete origin v0.1.1` and `git tag -d v0.1.1`
  - no tag was pushed, so nothing to delete
- [x] delete the scratch clone

### Task 6: Verify acceptance criteria

- [x] CI runs only on pushes to `main`, with a read-only token that is not persisted
  - ➕ plus `workflow_dispatch` for reruns without a commit (D63)
- [x] a `v*` tag that matches both version values produces a published release with the zip and its checksum
- [x] a mismatched or malformed tag fails before any build
- [x] no third-party actions in either workflow
  - ➕ both actions are pinned to commit SHAs (D63)
- [x] run `swift build`, `swift test` and `swift format lint --strict --recursive Sources Tests App` locally - must pass

### Task 7: [Final] Update documentation

- [x] confirm README, `docs/README.md`, `AGENTS.md` and D62 match what the workflows actually do (runner, Xcode version, cache)
  - the release process moved to `docs/releasing.md`, which also covers `make test-strict` (D65) and the changelog; D62 is marked superseded in part by D63 and D65
- [x] move this plan to `docs/plans/completed/`

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification:**

- install the `v0.1.0` release by following the README "Install" steps with the installed app quit, and launch it once

**Release habit:**

- every release starts with a `chore: release X.Y.Z` commit that bumps both version values; the workflow rejects the tag otherwise
- a failed release: fix, delete the tag (and the release if it was created), tag again

**Quota:**

- watch the monthly Actions usage in the repository's billing page after the first weeks; if `main` pushes are frequent, the trigger can move to a `paths` filter later
