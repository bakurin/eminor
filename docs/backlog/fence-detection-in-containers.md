---
worth: later
where: Sources/EMinorCore/Markdown/MarkdownStyler+CodeBlocks.swift
added: 2026-11-27
---
# fences without an info string after a tab or deep list indentation are not dimmed

`openingFence` counts a tab before the fence as four columns and knows nothing about container columns. A fence with an info string that it misses (`"-\t```py"`, `">\t```py"`, `"- a\n\n\t```py"`, `"-    ```py"`) is recognised through `CodeBlock.language` and styled as a fence. A fence without an info string in the same positions is still styled as indented code: its fence line is not dimmed and its block stays range-based, so `">\t```\n> x\nafter"` and `"- a\n\n\t```\n\tx\n- b"` paint the next line with the code background.

Other gaps:

- a NUL or lone CR in the indentation misleads `openingFence`; the content-line clamp keeps the damage inside the node
- an indented code block right after a quoted fence (`"> ```py\n> x\n    ```"`) is taken as its closing fence

Fix: decide fencedness for a block without an info string from a byte check that knows the container's content column, or compute tab stops relative to it. Pin the cases in `MarkdownParserCharacterizationTests` first. The unknown that settles worth: whether tab-indented fences occur in real notes.
