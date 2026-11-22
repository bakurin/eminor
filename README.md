# E Minor

A native macOS menu-bar app for quick markdown notes in a floating panel, scriptable through the `eminor` CLI. Notes are plain `.md` files in a folder you choose (iCloud Drive by default), so any editor and any sync tool can work with them.

## Status

Early development. Neither the app nor the CLI exists yet.

What exists: the `EMinorCore` Swift package, which reads and writes the note file format (frontmatter, metadata, body, title, tags, filename slugs) in memory, and reads, validates and writes the settings file `~/.config/eminor/config.json` (see [`docs/spec/settings.md`](docs/spec/settings.md)). It does not read or write notes on disk yet.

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
