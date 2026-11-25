# E Minor

A native macOS menu-bar app for quick markdown notes in a floating panel, scriptable through the `eminor` CLI. Notes are plain `.md` files in a folder you choose (iCloud Drive by default), so any editor and any sync tool can work with them.

## Status

Early development. Neither the app nor the CLI exists yet.

What exists: the `EMinorCore` Swift package.

- The note file format in memory: frontmatter, metadata, body, title, tags, filename slugs
- The settings file `~/.config/eminor/config.json`: read, validated and written (see [`docs/spec/settings.md`](docs/spec/settings.md))
- `FolderStore`, which scans a notes folder into an index and loads, saves, creates, moves and trashes notes on disk. Writes are atomic, reading a note never rewrites it, and duplicate IDs from copied files are resolved. Several processes can share one folder: new filenames are claimed exclusively, and a save reports a conflict instead of overwriting a file that changed since it was read
- The data logic behind the CLI commands: note refs (full ID, ID suffix or path), listing by folder and tags, search over titles and bodies ignoring case and accents, the `doctor` report and its ID fix, appending to a note and updating its tags

## Build and test

Requires macOS 26 and Xcode with Swift 6.2 or later.

```sh
swift build
swift test
swift format lint --strict --recursive Sources Tests
```

## Documentation

Design documents and specs live in [`docs/`](docs/README.md). The note file format is defined in [`docs/spec/file-format.md`](docs/spec/file-format.md). Contributor conventions are in [`AGENTS.md`](AGENTS.md).

## License

MIT, see [LICENSE](LICENSE).
