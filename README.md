# E Minor

A native macOS menu-bar app for quick markdown notes in a floating panel, scriptable through the `eminor` CLI. Notes are plain `.md` files in a folder you choose (iCloud Drive by default), so any editor and any sync tool can work with them.

## Status

Early development. The `eminor` CLI works on a notes folder without the app; the app does not exist yet.

What exists:

- The `EMinorCore` Swift package:
  - The note file format in memory: frontmatter, metadata, body, title, tags, filename slugs
  - The settings file `~/.config/eminor/config.json`: read, validated and written (see [`docs/spec/settings.md`](docs/spec/settings.md))
  - `FolderStore`, which scans a notes folder into an index and loads, saves, creates, moves and trashes notes on disk. Writes are atomic, reading a note never rewrites it, and duplicate IDs from copied files are resolved. Several processes can share one folder: new filenames are claimed exclusively, and a save reports a conflict instead of overwriting a file that changed since it was read
  - The data logic behind the CLI commands: note refs (full ID, ID suffix or path), listing by folder and tags, search over titles and bodies ignoring case and accents, the `doctor` report and its ID fix, appending to a note and updating its tags
- The `eminor` CLI with the data and settings commands: `note list/new/cat/append/write/tag/mv/rm`, `search`, `folder list`, `doctor [--fix]` and `config path/list/get/set/unset`, with text or `--json` output. On macOS every access to a note file is coordinated with iCloud and other apps through `NSFileCoordinator`.
- The UI commands `panel show/hide/toggle`, `note open` and `note new --open`, which drive the app over the control socket and launch it when it is not running. The app does not exist yet, so they exit with code 3 (`app_unreachable`) until it ships

## Build and test

Requires macOS 26 and Xcode with Swift 6.2 or later.

```sh
swift build
swift test
swift format lint --strict --recursive Sources Tests
```

## Using the CLI

Run the CLI from the repository with `swift run`, which builds it first:

```sh
swift run eminor --help
swift run eminor note list --dir ~/Notes
```

Or build a release binary and put it on your `PATH`:

```sh
swift build -c release --product eminor
cp .build/release/eminor ~/.local/bin/
```

This copy is a stop-gap: the app's "Install Command-Line Tool…" will put a link at the same path, so remove the copied binary once the app installs the CLI.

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

The UI commands need the app: `eminor panel show`, `eminor panel hide`, `eminor panel toggle`, `eminor note open <ref>` and `eminor note new --open`. They talk to the running app over a Unix socket (`--socket PATH` or `EMINOR_SOCKET` overrides the default) and launch the app when it is not running, except `panel hide`, which succeeds without it. Without the app they exit with code 3.

A note is named by its full ID, the last 4 or more characters of its ID, or its path relative to the notes folder (`work/plan`). The full command reference, output formats and exit codes are in [`docs/spec/cli.md`](docs/spec/cli.md).

## Documentation

Design documents and specs live in [`docs/`](docs/README.md). The note file format is defined in [`docs/spec/file-format.md`](docs/spec/file-format.md). Contributor conventions are in [`AGENTS.md`](AGENTS.md).

## License

MIT, see [LICENSE](LICENSE).
