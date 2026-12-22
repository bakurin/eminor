# E Minor

Quick markdown notes in a floating macOS panel, one hotkey away and scriptable from the command line.

Website: [eminor.app](https://eminor.app)

E Minor lives in the menu bar. `⌃⌥N` shows a panel over whatever you are working on, full-screen apps included, with the note styled as you type. Every note is a plain `.md` file in a folder you choose (iCloud Drive by default), so any editor, sync tool or script can work with it, and the `eminor` CLI creates, searches, edits and opens notes from a terminal or a coding agent.

![An E Minor note with its markdown styled in place](docs/images/panel.png)

## Features

- Floating panel with a global hotkey, always on top if you want it, and fading when inactive
- The panel's title bar shows the title of the open note
- Two modes for the open note: Visual, which hides the markdown markers, and Markdown, which styles the source in place (markers dimmed). `⇧⌘E` switches; `openNotesIn` chooses the mode notes open in
- Formatting shortcuts (`⌘B`, `⌘I`, `⌘E`, headings, lists, quote, code block) and list keys: `Return` continues a list, quote or table, `Tab` and `⇧Tab` change the level, numbers are renumbered; the Format submenu in the action menu lists them
- Slash menu: type `/` at the start of a line or after a space to insert a heading, list, task, quote, code block, table, rule or link by name; works in both modes
- Optional format bar below the editor (buttons for bold, italic, headings, lists and more, shown pressed or disabled from the cursor's position); Show Format Bar in the Format submenu or Settings, or `eminor config set formatBar true`
- Syntax highlighting in fenced code blocks, clickable task checkboxes and `⌘`-click links
- Copy as Markdown (`⇧⌘C`) and Note Info (`⇧⌘I`)
- Back and Forward through the notes you opened in the session (`⌘[` and `⌘]`)
- Switcher (`⌘P`) with fuzzy search, tag editing and note creation; action menu (`⌘K`)
- Pin notes (`⇧⌘P`) to list them first in the switcher and the menu bar menu; `eminor note pin`, `eminor note unpin` and `eminor note list --pinned` do the same from the CLI
- Share the open note from the panel's toolbar, or export it as Markdown or as a PDF from the action menu
- Autosave; notes changed by the CLI, other editors or iCloud show up live
- iCloud conflicts are kept as sibling conflict notes, never lost
- Notes that iCloud keeps online only ("Optimize Mac Storage") are listed by filename without downloading the folder; a note you open shows "Downloading…" and opens by itself when it arrives
- `eminor` CLI for notes, search, folders, settings and the panel, with text or `--json` output
- An agent skill that teaches Claude Code and Codex to manage notes through the CLI

E Minor is in early development. The [design documents](docs/README.md) track what is specified and what is built, and the [changelog](CHANGELOG.md) lists what changed in each release.

## Install

Requires macOS 26 on Apple silicon. Releases are signed ad hoc and not notarized, so macOS asks you to confirm the first launch.

Download `EMinor-X.Y.Z.zip` and its `.sha256` file from the [latest release](https://github.com/bakurin/eminor/releases/latest), or with the GitHub CLI (replace `X.Y.Z` with the version):

```sh
tmp=$(mktemp -d)
gh release download vX.Y.Z -R bakurin/eminor -p 'EMinor-*' -D "$tmp"
(cd "$tmp" && shasum -a 256 -c EMinor-X.Y.Z.zip.sha256 && ditto -x -k EMinor-X.Y.Z.zip .)
```

When updating, quit E Minor from its menu first so it saves the open note. Then install and clean up:

```sh
rsync -a --delete "$tmp/EMinor.app/" /Applications/EMinor.app/
rm -rf "$tmp"
open /Applications/EMinor.app
```

`gh` downloads are not quarantined. A zip downloaded through a browser is, and macOS refuses to open the app: run `xattr -dr com.apple.quarantine /Applications/EMinor.app`, or open System Settings ▸ Privacy & Security and choose Open Anyway.

## Getting started

On first launch E Minor offers to create the notes folder (`~/Library/Mobile Documents/com~apple~CloudDocs/Notes`, or `~/Notes` without iCloud Drive). `⌃⌥N` toggles the panel; Settings (`⌘,`, or "Settings…" in the menu bar menu) change the hotkey, the appearance, the panel and launch at login. Settings live in `~/.config/eminor/config.json` and apply live when the CLI or an editor changes them.

To use `eminor` from any terminal, choose "Tools ▸ Install Command-Line Tool…" in the menu bar menu. It links the CLI inside `EMinor.app` at `~/.local/bin/eminor`; add `~/.local/bin` to your `PATH` if it is not there yet. A file or a link at that path that does not point into an app bundle is replaced only after you confirm. To uninstall, `rm ~/.local/bin/eminor`.

To let a coding agent manage your notes, choose "Tools ▸ Install Agent Skill…". It copies the bundled skill (`Skills/eminor/`) to `~/.claude/skills/eminor` when `~/.claude` exists and to `~/.agents/skills/eminor` when Codex's home (`CODEX_HOME` or `~/.codex`) exists, and always to the Claude Code folder when neither exists. The skill steers the agent to the CLI instead of editing `.md` files directly, which would bypass atomic writes, `updated` stamping, IDs and conflict handling. A folder that E Minor did not install is left alone. The copy is not updated by the app: reinstall after updating E Minor and restart running agent sessions. To uninstall, remove the folder.

## Using the CLI

Tell the CLI where your notes are with `--dir PATH` on each command, the `EMINOR_DIR` environment variable, or once in the settings file:

```sh
eminor config set notesDir ~/Notes
```

Options such as `--dir` and `--json` go after the subcommand. Text that starts with `-` goes last, after `--`. A few examples:

```sh
echo "Call the bank" | eminor note new --title "Inbox" --tag todo --stdin
eminor note list --tag todo
eminor note pin inbox
eminor note list --pinned
eminor note append inbox -- "- buy milk"
eminor search meeting notes --limit 5
eminor note cat 3f9a --json
eminor doctor
```

The data commands work on the folder without the app; on macOS every access to a note file is coordinated with iCloud and other apps. The UI commands need the app: `eminor panel show`, `eminor panel hide`, `eminor panel toggle`, `eminor note open <ref> [--visual | --markdown]` and `eminor note new --open`. They talk to the running app over a Unix socket (`--socket PATH` or `EMINOR_SOCKET` overrides the default) and launch the app when it is not running, except `panel hide`, which succeeds without it. Without the app they exit with code 3.

A note is named by its full ID, the last 4 or more characters of its ID, or its path relative to the notes folder (`work/plan`). The full command reference, output formats and exit codes are in [`docs/spec/cli.md`](docs/spec/cli.md).

## Building from source

Requires macOS 26, Xcode with Swift 6.2 or later, and [XcodeGen](https://github.com/yonaskolb/XcodeGen) for the app. The `.xcodeproj` is generated from `project.yml` and not committed.

```sh
make test                         # swift test
make test-strict                  # the tests again on a one-thread concurrency pool
make lint                         # swift format lint --strict --recursive Sources Tests App
make format                       # format the sources in place
make check                        # lint, test and build the app
make app                          # Debug build
make app CONFIGURATION=Release    # Release build
make run                          # build and open the app
make install                      # build a Release app and install or update /Applications/EMinor.app
```

`make` with no target lists every target. The first build fetches the `swift-markdown` and `swift-argument-parser` packages. `make app` builds against the committed `Package.resolved` (copied into the generated Xcode project by `make project`) and does not re-resolve; run `swift package resolve` first after changing dependencies (D42).

`make app` puts the ad hoc signed app in `build/Build/Products/<Configuration>/EMinor.app`; `make clean` removes `build/`, `.build/` and the generated project. Only one instance runs at a time: quit the running app from its menu before `make run` starts a new build. `make install` quits the running app (through the app's own quit, so the open note is saved), copies the Release build into `/Applications` (set `INSTALL_DIR` to install elsewhere) and opens it. The first run may ask whether your terminal may control E Minor; that permission is what lets it quit the app. After the first install, choose "Tools ▸ Install Command-Line Tool…" from the installed app so `eminor` links into `/Applications/EMinor.app` rather than into a build folder.

`swift run eminor --help` runs the CLI from the repository, and `make cli` builds a standalone release binary at `.build/release/eminor`. The manual UI checklist is in [`docs/app-checklist.md`](docs/app-checklist.md).

## Documentation

Design documents and specs live in [`docs/`](docs/README.md); the note file format is defined in [`docs/spec/file-format.md`](docs/spec/file-format.md). Coding conventions are in [`AGENTS.md`](AGENTS.md), and the release process in [`docs/releasing.md`](docs/releasing.md).

## Contributing

Bug reports and suggestions are welcome as issues; pull requests are not accepted. See [CONTRIBUTING.md](CONTRIBUTING.md), and [SECURITY.md](SECURITY.md) for reporting a vulnerability.

## License

MIT, see [LICENSE](LICENSE). The licenses of the bundled third-party packages are in [`Licenses/`](Licenses) and inside the app at `EMinor.app/Contents/Resources/Licenses`.
