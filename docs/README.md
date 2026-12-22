# E Minor documentation

E Minor is a native macOS app for quick markdown notes in a floating panel, scriptable through the `eminor` CLI. Notes are plain `.md` files in a folder you choose.

| Document | What it covers | Status |
|---|---|---|
| [vision.md](vision.md) | Problem, goals, non-goals, MVP scope, future ideas | Draft |
| [architecture.md](architecture.md) | Modules, responsibilities, data flow, concurrency, platform support | Draft |
| [decisions.md](decisions.md) | Decision log with rationale and rejected alternatives | Draft |
| [spec/file-format.md](spec/file-format.md) | On-disk format v1: folders, filenames, frontmatter, identity | Draft v1 |
| [spec/cli.md](spec/cli.md) | `eminor` command reference, refs, output, exit codes, config | Draft v2 |
| [spec/control-protocol.md](spec/control-protocol.md) | Unix socket protocol between the CLI (or any client) and the app | Draft v1 |
| [spec/app.md](spec/app.md) | Mac app behaviour: panel, hotkey, menu bar, switcher, editor, Visual and Markdown modes, saving | Draft v1; skeleton, editor styling, Visual and Markdown modes, switcher, Settings, CLI installation and notes not downloaded implemented (iCloud verification pending) |
| [spec/visual-editor.md](spec/visual-editor.md) | Editable Visual mode that replaced Preview, formatting commands, slash menu, format bar | Phases 2 to 4 (Visual mode, formatting commands, list keys, Format submenu, slash menu, format bar) implemented |
| [spec/settings.md](spec/settings.md) | Settings: config file, Settings window, live reload, CLI `config` commands | Draft v2 |
| [spec/sync-and-conflicts.md](spec/sync-and-conflicts.md) | iCloud, external changes, conflict handling | Draft v1; folder watching implemented; iCloud conflict versions implemented (two-device verification pending); notes not downloaded implemented (iCloud verification pending) |
| [app-checklist.md](app-checklist.md) | Manual checklist that verifies the app's UI | Draft |
| [releasing.md](releasing.md) | CI, tagging and publishing a release | Current |
| [../site/README.md](../site/README.md) | The `eminor.app` website: files, agent content, crawling, deploying on Cloudflare | Current |

Each spec ends with **Open questions** to settle before its implementation is planned; the section is removed once all are resolved.

## Building and running

The app skeleton, editor styling, Visual and Markdown modes, switcher, Settings window and About panel are implemented (`App/`, `Sources/EMinorAppCore`); `xcodegen generate` and `xcodebuild -scheme EMinor build` build it, see the repository [README](../README.md#building-from-source). The Swift package builds and tests with `swift build` and `swift test`. `swift run eminor …` runs the CLI from the repository (for example `swift run eminor note list --dir ~/Notes`); the repository [README](../README.md#getting-started) shows how to install the CLI bundled in the app ("Tools ▸ Install Command-Line Tool…") and set the notes folder; "Tools ▸ Install Agent Skill…" installs the bundled agent skill that steers coding agents to the CLI ([spec/app.md](spec/app.md#agent-skill)). [architecture.md](architecture.md#cli) describes how a CLI command runs.

CI runs on pushes to `main` that change more than `site/`, and a `vX.Y.Z` tag publishes a release; see [releasing.md](releasing.md) and [D62](decisions.md#d62-ci-and-releases-run-on-github-actions). Issues are welcome and pull requests are not accepted ([CONTRIBUTING.md](../CONTRIBUTING.md), [D63](decisions.md#d63-public-repository-issues-only)).

## Process

1. Review one spec at a time and resolve its open questions
2. Plan that piece in `docs/plans/` and implement it
3. Keep the spec in sync with the implementation; a spec change that breaks compatibility bumps its version

Suggested order: file format → settings → CLI (data commands) → control protocol → app → sync and conflicts.
