---
worth: later
where: Sources/EMinorCore/MarkdownStyler+Blocks.swift
added: 2026-11-27
---
# fences after a tab or deep list indentation are not dimmed

`openingFence` counts a tab before the fence as four columns and knows nothing about container columns, so blocks that `swift-markdown` parses as fenced are styled as indented code: `"-\t```py"`, `">\t```py"`, tab-indented list content (`"- a\n\n\t```py"`) and `"-    ```py"`. Their fence lines are not dimmed as `.syntax`. Found by the second plan review of `docs/plans/20261127-code-highlighting.md`; highlighting is unaffected because it reads `CodeBlock.language` from the parser instead.

Fix: decide fencedness from the parser (`CodeBlock.language != nil` means fenced with an info string; a fenced block without one still needs a byte check), or compute tab stops relative to the container's content column. Pin the cases in `MarkdownParserCharacterizationTests` first. The unknown that settles worth: whether tab-indented fences occur in real notes.
