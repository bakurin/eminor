# E Minor

A native macOS menu-bar app for quick markdown notes in a floating panel, scriptable through the `eminor` CLI. Notes are plain `.md` files in a folder you choose (iCloud Drive by default), so any editor and any sync tool can work with them.

## Status

Early development. The `eminor` CLI works on a notes folder without the app. The app is a skeleton: menu-bar item, floating panel with a global hotkey, an editor with markdown styling (markers dimmed, not hidden) with syntax highlighting in fenced code blocks (keywords, strings, numbers and comments for Swift, Go, JavaScript, TypeScript, PHP, Python, shell, YAML, JSON and SQL), clickable task checkboxes and `⌘`-click links, a read-only Preview of the rendered note (`⌘E` or the action menu switches between Edit and Preview; the `openNotesIn` setting picks the mode existing notes open in; links open with a plain click and checkboxes toggle with a click), autosave and external-change handling, the notes folder picker and the control server. Bare URLs are not styled or clickable yet. The action menu (`⌘K` or the "…" button in the panel) lists the note actions. The switcher (`⌘P`: fuzzy search, open, create and tag editing) is built. Settings (`⌘,` or "Settings…" in the menu bar menu: General with Open notes in (Preview or Edit), Appearance, Panel with hide scroll bars, always on top and inactive opacity, launch at login, shortcut recorder) can be changed in the Settings window, and changes to `config.json` made by the CLI or an editor apply live without a restart. The app watches the notes folder (FSEvents), so notes changed by the CLI, other editors or iCloud show up in the switcher and in the open note without a restart; a folder on a network volume is not watched and is rescanned when the switcher opens. When iCloud reports a note edited on two devices, each other version is saved as a conflict note next to the original, the menu bar menu shows a warning while conflict notes exist, and the switcher has a conflicts-only mode. The app bundles the `eminor` CLI, which "Tools ▸ Install Command-Line Tool…" links into `~/.local/bin`, and an agent skill that "Tools ▸ Install Agent Skill…" installs for Claude Code and Codex.

What exists:

- The `EMinorCore` Swift package:
  - The note file format in memory: frontmatter, metadata, body, title, tags, filename slugs
  - The settings file `~/.config/eminor/config.json`: read, validated and written (see [`docs/spec/settings.md`](docs/spec/settings.md))
  - `FolderStore`, which scans a notes folder into an index and loads, saves, creates, moves and trashes notes on disk. Writes are atomic, reading a note never rewrites it, and duplicate IDs from copied files are resolved. Several processes can share one folder: new filenames are claimed exclusively, and a save reports a conflict instead of overwriting a file that changed since it was read
  - The data logic behind the CLI commands: note refs (full ID, ID suffix or path), listing by folder and tags, search over titles and bodies ignoring case and accents, the `doctor` report and its ID fix, appending to a note and updating its tags
  - `MarkdownStyler`, which turns a note body into style runs, task checkboxes and links (parsed with `swift-markdown`)
    - `PreviewRenderer`, which turns a note body into the display text, style runs, blocks, tables, links and checkboxes shown by Preview
    - `CodeHighlighter` and `CodeLanguage`, which colour keywords, strings, numbers and comments in fenced code blocks (D52)
- The `eminor` CLI with the data and settings commands: `note list/new/cat/append/write/tag/mv/rm`, `search`, `folder list`, `doctor [--fix]` and `config path/list/get/set/unset`, with text or `--json` output. On macOS every access to a note file is coordinated with iCloud and other apps through `NSFileCoordinator`.
- The `eminor` CLI is bundled in `EMinor.app` (`Contents/Helpers/eminor`); "Tools ▸ Install Command-Line Tool…" in the menu bar menu links it into `~/.local/bin` (needs an app build, see below)
- The UI commands `panel show/hide/toggle`, `note open` (with `--edit` or `--preview`) and `note new --open`, which drive the app over the control socket and launch it when it is not running. They exit with code 3 (`app_unreachable`) when the app cannot be started

## Build and test

Requires macOS 26 and Xcode with Swift 6.2 or later.

```sh
make test     # swift test
make lint     # swift format lint --strict --recursive Sources Tests App
make format   # format the sources in place
make check    # lint, test and build the app
```

`make` with no target lists every target. The first build fetches the `swift-markdown` package. `make app` builds against the committed `Package.resolved` (copied into the generated Xcode project by `make project`) and does not re-resolve; run `swift package resolve` first after changing dependencies (D42).

## Building and running the app

Requires [XcodeGen](https://github.com/yonaskolb/XcodeGen). The `.xcodeproj` is generated from `project.yml` and not committed.

```sh
make app                          # Debug build
make app CONFIGURATION=Release    # Release build
make run                          # build and open the app
make install                      # build a Release app and install or update /Applications/EMinor.app
```

`make install` quits the running app (through the app's own quit, so the open note is saved), copies the Release build into `/Applications` (set `INSTALL_DIR` to install elsewhere) and opens it. The first run may ask whether your terminal may control E Minor; that permission is what lets it quit the app. After the first install, choose "Tools ▸ Install Command-Line Tool…" from the installed app so `eminor` links into `/Applications/EMinor.app` rather than into a build folder.

`make app` runs `xcodegen generate` and `xcodebuild` and puts the locally signed (ad hoc) app in `build/Build/Products/<Configuration>/EMinor.app`. `make clean` removes `build/`, `.build/` and the generated project. Only one instance runs at a time: quit the running app from its menu before `make run` starts a new build. On first launch it offers to create the notes folder (`~/Library/Mobile Documents/com~apple~CloudDocs/Notes`, or `~/Notes` without iCloud Drive). The default global hotkey `⌃⌥N` toggles the panel. The manual UI checklist is in [`docs/app-checklist.md`](docs/app-checklist.md).

## Releasing

CI (`.github/workflows/ci.yml`) runs `make lint`, `make test` and a Release `make app` on every push to `main`. The release workflow (`.github/workflows/release.yml`) runs for every pushed `vX.Y.Z` tag: it checks that the tag equals `MARKETING_VERSION` in `project.yml` and `EMinorVersion.current`, runs the same three targets, and publishes a GitHub release with `EMinor-X.Y.Z.zip` and `EMinor-X.Y.Z.zip.sha256`. The release notes are the commit subjects since the previous tag. Both run on the `xcode-27` runner with Xcode 27.2 (D62).

To release, bump `MARKETING_VERSION` and `EMinorVersion.current` to the same version in a `chore: release X.Y.Z` commit on `main`, then tag and push:

```sh
git tag vX.Y.Z && git push origin main vX.Y.Z
```

A tag that does not match both values fails before any build. To redo a failed release, delete the tag (and the release if it was created) and tag again.

To install a release (Apple silicon only; the build is arm64 and signed ad hoc, not notarized), replace `X.Y.Z` with the version:

```sh
tmp=$(mktemp -d)
gh release download vX.Y.Z -R bakurin/eminor -p 'EMinor-*' -D "$tmp"
(cd "$tmp" && shasum -a 256 -c EMinor-X.Y.Z.zip.sha256 && ditto -x -k EMinor-X.Y.Z.zip .)
```

Quit E Minor from its menu so it saves the open note, then install and clean up:

```sh
rsync -a --delete "$tmp/EMinor.app/" /Applications/EMinor.app/
rm -rf "$tmp"
open /Applications/EMinor.app
```

`gh` downloads do not set the quarantine flag. A zip downloaded through a browser does, and macOS refuses to open the app: run `xattr -dr com.apple.quarantine /Applications/EMinor.app`, or open System Settings ▸ Privacy & Security and choose Open Anyway.

## Using the CLI

Run the CLI from the repository with `swift run`, which builds it first:

```sh
swift run eminor --help
swift run eminor note list --dir ~/Notes
```

To use `eminor` from any terminal, choose "Tools ▸ Install Command-Line Tool…" in the menu bar menu. It links the CLI inside `EMinor.app` at `~/.local/bin/eminor`; add `~/.local/bin` to your `PATH` if it is not there yet. A file or a link at that path that does not point into an app bundle is replaced only after you confirm. Because the link points into the app, `eminor panel show` and the other UI commands start the very app the link belongs to. To uninstall, remove the link:

```sh
rm ~/.local/bin/eminor
```

`make cli` builds a standalone release binary at `.build/release/eminor` for development.

Tell the CLI where your notes are with `--dir PATH` on each command, the `EMINOR_DIR` environment variable, or once in the settings file:

```sh
eminor config set notesDir ~/Notes
```

Options such as `--dir` and `--json` go after the subcommand. Text that starts with `-` goes last, after `--`. A few examples:

```sh
echo "Call the bank" | eminor note new --title "Inbox" --tag todo --stdin
eminor note list --tag todo
eminor note append inbox -- "- buy milk"
eminor search meeting notes --limit 5
eminor note cat 3f9a --json
eminor doctor
```

The UI commands need the app: `eminor panel show`, `eminor panel hide`, `eminor panel toggle`, `eminor note open <ref> [--edit | --preview]` and `eminor note new --open`. They talk to the running app over a Unix socket (`--socket PATH` or `EMINOR_SOCKET` overrides the default) and launch the app when it is not running, except `panel hide`, which succeeds without it. Without the app they exit with code 3.

A note is named by its full ID, the last 4 or more characters of its ID, or its path relative to the notes folder (`work/plan`). The full command reference, output formats and exit codes are in [`docs/spec/cli.md`](docs/spec/cli.md).

## Agent skill

The app bundles an agent skill (`Skills/eminor/`) that teaches Claude Code and Codex to manage your notes through the `eminor` CLI and its `--json` output instead of editing the `.md` files directly, which would bypass atomic writes, `updated` stamping, IDs and conflict handling. Choose "Tools ▸ Install Agent Skill…" in the menu bar menu: it copies the skill to `~/.claude/skills/eminor` when `~/.claude` exists and to `~/.agents/skills/eminor` when Codex's home (`CODEX_HOME` or `~/.codex`) exists, and always to the Claude Code folder when neither exists. A folder that was not installed by E Minor is left alone. The skill uses the `eminor` command, so install that too. The copy is not updated by the app: reinstall after updating E Minor and restart running agent sessions. To uninstall, remove the folder:

```sh
rm -r ~/.claude/skills/eminor
```

## Documentation

Design documents and specs live in [`docs/`](docs/README.md). The note file format is defined in [`docs/spec/file-format.md`](docs/spec/file-format.md). Contributor conventions are in [`AGENTS.md`](AGENTS.md).

## License

MIT, see [LICENSE](LICENSE).
