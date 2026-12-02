---
worth: later
where: Sources/EMinorCore/Markdown/MarkdownStyler+Inlines.swift
added: 2026-11-26
---
# bare URLs are not styled or clickable

`https://…` and `www.…` in a note stay plain text: `swift-markdown` 0.9.0 creates `Link` nodes only for `[text](url)` and `<url>` (pinned in `MarkdownParserCharacterizationTests`), so the styler has nothing to style and no `LinkSpan` to hit-test. Deferred by the maintainer in the editor styling plan.

Options: a GFM-style URL scanner in `EMinorCore` run over text outside code, links and HTML (Linux-safe, testable with the styler tables), or `NSDataDetector` in `EMinorAppCore` (macOS only, locale-dependent matching). Either would feed `MarkdownStyler`'s span collector (`link` kind plus a `LinkSpan`), so the `⌘`-click path (`LinkTarget`, `EditorSession.openLink`) needs no change. The unknown that settles worth: whether `⌘`-click on bare URLs is missed in daily use.
