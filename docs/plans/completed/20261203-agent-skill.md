# Agent skill

## Overview

- Ship an agent skill (`SKILL.md` format, shared by Claude Code and Codex) inside `EMinor.app` that teaches a coding agent to manage the user's notes through the `eminor` CLI, with guardrails
- "Tools ▸ Install Agent Skill…" in the menu bar menu copies it into `~/.claude/skills/eminor` and Codex's user skills folder for the agents present on the Mac
- Agents otherwise tend to edit the `.md` files directly, which bypasses atomic writes, `updated` stamping, IDs and conflict handling; the skill steers them to the CLI and its `--json` output
- Modelled on umputun/agterm's skill installer (`agtermCore/Sources/agtermCore/SkillInstall.swift`, `agterm/SkillInstaller.swift`) with two changes: an atomic replacement and a versioned marker

## Context (from discovery)

- Existing pattern to mirror: `Sources/EMinorAppCore/CommandLineToolInstallation.swift` (bundle paths, `@concurrent run`), `CommandLineToolInstaller.swift` (`inspect()` returning `CommandLineToolState`, `rename(2)` replacement), `CommandLineToolInstallError.swift`; app shell in `App/AppController.swift` (`installCommandLineTool`, `showInstallResult`, `showInstallFailure`), `App/MenuBarContent.swift`, `App/CommandLineToolInstallError+Text.swift`
- Tests to mirror: `Tests/EMinorAppCoreTests/CommandLineToolInstallerTests.swift` (parameterized inspection table; permission tests with `@Test(.enabled(if: getuid() != 0))` and `makeReadOnly` / `restorePermissions` from `TestSupport.swift`), `CommandLineToolInstallationTests.swift`
- CLI command tree for the drift guard: `Sources/EMinorCLIKit/RootCommand.swift` and the group commands, all with explicit `commandName`; `Tests/EMinorCLIKitTests/EMinorVersionTests.swift` already locates repository files through `#filePath`
- Bundling: `project.yml` target `EMinor` (`sources` holds only `App` today); `AppController.init` reads `CFBundleShortVersionString` into a local constant
- `EMinorAppCore` is macOS-only (files wrapped in `#if os(macOS)`), so Darwin calls (`renamex_np`) are allowed there. `LineIterator` is internal to `EMinorCore`; the marker code avoids line splitting instead
- Last decision is D59; this change adds D60

## Development Approach

- **testing approach**: Regular (code first, then tests); every task ends with its tests
- complete each task fully before moving to the next
- make small, focused changes; one commit per task with a Conventional Commit prefix
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
  - tests cover both success and error scenarios
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- before a task is done: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App`; tasks touching `App/` or `project.yml` also `make project` and `xcodebuild -scheme EMinor -configuration Debug build`

## Testing Strategy

- **unit tests**: Swift Testing (`@Test`, `#expect`, parameterized `@Test(arguments:)`), file system tests inside `withTemporaryRoot`, no mocking libraries
- **repository tests**: the bundled skill files are checked by tests that read them from the repository (frontmatter, drift against the CLI in both directions)
- **app UI**: no automated UI tests in this project; `docs/app-checklist.md` gets rows for the menu item and the alert

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep plan in sync with actual work done

## Solution Overview

- **Skill source** lives in the repository at `Skills/eminor/` (`SKILL.md` + `reference.md`) and is copied by `project.yml` (folder resource `Skills`) into `EMinor.app/Contents/Resources/Skills/eminor/`
- **Installer** in `EMinorAppCore`: validates and marks the source once, picks targets, then for each target inspects the destination without following links, stages a marked copy outside `skills/`, and moves it into place atomically. A destination that is not ours is skipped, never replaced and never asked about
- **App shell** reads the environment (`CODEX_HOME`) and the bundle, runs the installer and shows one alert whose style and paths come from `EMinorAppCore`
- **Copy, not link** (D60): agterm does the same; a copy survives the app being moved. Staleness is handled by reinstalling after an app update, which the alert says
- **Ownership marker** `<!-- eminor-skill <version> -->` is appended by the installer as the last line of `SKILL.md`, so the repository file needs no manual version bump and a later "outdated skill" warning stays possible

## Technical Details

### Targets

| Agent | Present when | Destination |
|---|---|---|
| Claude Code | `~/.claude` exists | `~/.claude/skills/eminor` |
| Codex | the Codex home exists: an absolute `CODEX_HOME` from the app's environment, else `~/.codex` | `~/.agents/skills/eminor` (confirmed in Task 1) |

- Each present agent is a target; with neither present, Claude Code is the only target (the action is never a no-op)
- `App/` reads `CODEX_HOME` and passes the raw `String?` to `AgentSkillInstallation`; a pure helper in `EMinorAppCore` turns it into a URL: an absolute path is used as is, anything else (unset, empty, relative, `~`-prefixed, which Codex does not expand either) means `~/.codex`
- Task 1 result: current Codex documentation lists `$HOME/.agents/skills` as the user skills folder and does not mention `$CODEX_HOME/skills`. The Codex destination is therefore `~/.agents/skills/eminor`; presence is still detected through the Codex home, so `AgentSkillTarget.targets` takes the Codex destination from `homeDirectory` and uses `codexHome` only for the presence check. Codex documents no `name`/`description` length limit and says nothing about unknown frontmatter keys (assumed ignored); Claude Code truncates `description` plus `when_to_use` at 1,536 characters in the listing and accepts `allowed-tools` as a space- or comma-separated string or YAML list, e.g. `Bash(git add *) Bash(git status *)`

### Types (`Sources/EMinorAppCore`, each file wrapped in `#if os(macOS)`)

- `AgentSkillAgent`: `enum { case claudeCode, codex }`
- `AgentSkillTarget`: `agent`, `destination: URL`; `static func targets(homeDirectory:codexHome:isPresent:) -> [AgentSkillTarget]` (pure, presence passed in); `static func codexHome(environmentValue: String?, homeDirectory:) -> URL`; `func displayPath(homeDirectory:) -> String` (`~/…` when the destination's path components start with the home directory's, absolute otherwise)
- `AgentSkillMarker`: `static let prefix = "<!-- eminor-skill "`; `static func marked(_ skill: String, version: String) -> String` appends `<!-- eminor-skill <version> -->` as the last line, adding an LF first unless `skill.last?.isNewline` (CRLF is one `Character`, so a CRLF ending counts); `static func isMarked(_ skill: String) -> Bool` trims trailing whitespace and newlines, takes the text after `lastIndex(where: \.isNewline)` and checks it starts with `prefix`. No line splitting (AGENTS.md reserves that for `LineIterator`)
- `AgentSkillDestinationState` (internal): `enum { case absent, ours, foreign }`
- `AgentSkillSkipReason`: `enum { case foreignSkill, writeFailed }`
- `AgentSkillSkip`: `target`, `reason`
- `AgentSkillInstallReport`: `installed: [AgentSkillTarget]`, `skipped: [AgentSkillSkip]`; `var needsAttention: Bool { !skipped.isEmpty }` (targets are never empty, so nothing installed implies something skipped)
- `AgentSkillInstallError`: `enum { case sourceMissing }`: the source folder is missing, any file in it is unreadable, or its `SKILL.md` is not valid UTF-8
- `AgentSkillInstaller` (`Sendable`): `init(sourceURL:version:makeStagingDirectory: @escaping @Sendable (URL) throws -> URL)`; internal `func inspect(_ destination: URL) -> AgentSkillDestinationState`; `func install(into targets:) throws(AgentSkillInstallError) -> AgentSkillInstallReport`. Contract: `makeStagingDirectory` is called once per target that passed inspection, after inspection, with the target's `skills/` folder
- `AgentSkillInstallation`: facade like `CommandLineToolInstallation`: `init(bundleURL:homeDirectory:codexHomeEnvironmentValue: String?, version:)`, `static let sourcePathInBundle = "Contents/Resources/Skills/eminor"`, `@concurrent func run() async throws(AgentSkillInstallError) -> AgentSkillInstallReport`

### Install flow

1. Before the loop: check that the source folder exists and every file in it is readable, read `SKILL.md` with `String(validating:as: UTF8.self)` and mark it; any failure → throw `sourceMissing`
2. Per target, `inspect`: `attributesOfItem` on the destination (does not follow a link, so a dangling link counts as present)
   - no entry → `absent`
   - a directory whose `SKILL.md` decodes as UTF-8 and `isMarked` → `ours`
   - anything else (unmarked folder, folder without `SKILL.md`, invalid UTF-8, unreadable, plain file, any link) → `foreign` → skip `foreignSkill`
3. Create `skills/` with intermediates when missing. This must come before staging: `.itemReplacementDirectory` fails when the folder passed as `appropriateFor:` does not exist
4. Stage: `makeStagingDirectory(skillsFolder)` (default `FileManager.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: skillsFolder, create: true)`, on the same volume), copy the source folder into it, overwrite `SKILL.md` with the marked text
5. Move into place:
   - `absent`: `renamex_np(staged, destination, RENAME_EXCL)`; `EEXIST` (an entry appeared in the meantime) → skip `foreignSkill`, the entry is untouched
   - `ours`: `renamex_np(staged, destination, RENAME_SWAP)`, then `inspect` the item now at the staged path; any result other than `ours` (something replaced our copy after step 2) → swap back and skip `foreignSkill`; otherwise remove it
6. Remove the staging directory, except when a swap-back failed: then the foreign item is inside it, so it is left where it is (outside `skills/`) and the target is skipped `writeFailed`. Any other failure in 3–5 → skip `writeFailed`, continue with the next target; the old copy stays intact. A cleanup failure after a successful move does not fail the install

### Skill content (`Skills/eminor/`)

- `SKILL.md` frontmatter: `name: eminor`; a single-line `description` that also carries the trigger phrases (my notes, E Minor, eminor, add to my inbox note, find a note, …), at most 1024 characters (Claude Code truncates at 1,536; Codex documents no limit); `allowed-tools` with exact read-only rules: `Bash(eminor note list *)`, `Bash(eminor note cat *)`, `Bash(eminor search *)`, `Bash(eminor folder list *)`, `Bash(eminor doctor --json)`, `Bash(eminor doctor)` (no wildcard on `doctor`, so `--fix` prompts). The `~/.local/bin/eminor` fallback is not pre-approved and prompts. No `when_to_use`
- Body: always `--json`; refer to notes by full `id` from earlier output, never by guessed paths; `ambiguous` → show candidates; find with `search` (`#tag` quoted), `note list --folder/--tag`, `folder list`; create with `note new --title … --folder … --tag … --stdin` (heredoc); prefer `note append`; `note write --stdin` only for full rewrites after `note cat`; text starting with `-` after `--`; `note open <id> [--preview]` to show a note
- Guardrails: ask the user before `note rm`, `note write`, `note mv`; `doctor --fix` only on request; never create, edit or delete `.md` files in the notes folder directly; never touch `.trash/` or `.eminor-*.tmp`; report conflict notes, never merge or delete them; do not copy note content outside the conversation unless asked
- Setup problems: `eminor` not found → try `~/.local/bin/eminor`, else ask the user to choose "Tools ▸ Install Command-Line Tool…"; `no_notes_root` → choose a notes folder in E Minor's Settings; exit 3 → app unreachable (UI commands only); permission denied or a sandbox refusal (Codex's default sandbox blocks writes outside the workspace and may block the control socket) → ask the user to approve running the command outside the sandbox, never fall back to writing files directly
- `reference.md`: a "Common options" section (`--dir`, `--json`, `--socket` and which commands take them), then one `### eminor <path>` section per command with its own `--long` options, plus the note object, `line`, `doctor` JSON, error codes and exit codes; condensed from `docs/spec/cli.md`

### Drift guard

- Source of truth: `RootCommand` run with `--experimental-dump-help` (ArgumentParser's JSON tool-info), decoded with Foundation into command paths and each command's `--long` option names. No help-text parsing, no recursive walk of `configuration.subcommands`
- `reference.md`, per `### eminor <path>` section: every option of that command appears in its section (common options may appear in "Common options" instead), and every `--long` option in the section is an option of that command
- `reference.md` and `SKILL.md`: every `eminor <path>` mentioned (in prose, code blocks and `Bash(eminor …)` rules) is a known command path, and every `--long` option written after it on the same command line is an option of that command

### Alert (`App/`)

- Title: installed or not installed; style from `report.needsAttention`
- Installed agents (names from `AgentSkill+Text.swift`) with `displayPath`; skipped agents with their reason text (`foreignSkill`: a different `eminor` skill is there and was left alone; `writeFailed`: could not be written)
- Always: "Restart running agent sessions to pick up the skill." and "Reinstall after updating E Minor to refresh the skill."
- Always: "The skill uses the eminor command; install it with Tools ▸ Install Command-Line Tool… if you haven't."
- `sourceMissing` → failure alert: the skill is not bundled in this build

## What Goes Where

- **Implementation Steps**: spec and decision, skill files, repository tests, core installer, app wiring, docs
- **Post-Completion**: manual checks with real Claude Code and Codex sessions

## Implementation Steps

### Task 1: Confirm Codex and Claude Code skill rules, specify the agent skill, record D60

**Files:**
- Modify: `docs/spec/app.md`
- Modify: `docs/spec/cli.md`
- Modify: `docs/decisions.md`
- Modify: `docs/plans/20261203-agent-skill.md` (if the checks change Targets or frontmatter)

- [x] check current Codex documentation for the user-level skills folder (`$CODEX_HOME/skills` or `~/.agents/skills`), the `name`/`description` limits, and whether unknown frontmatter keys (`allowed-tools`) are ignored or rejected; check Claude Code's limits and `allowed-tools` rule syntax; update "Targets" and "Skill content" in this plan with the results
- [x] `docs/spec/app.md`: add "Tools ▸ Install Agent Skill…" to "Menu bar" and an "Agent skill" section (targets and `CODEX_HOME`, marker and overwrite rule, atomic replacement, alert contents, reinstall to refresh, uninstall by removing the folder)
- [x] `docs/spec/cli.md`: in "Installation", note that `Skills/eminor/reference.md` documents the CLI for agents and changes with it
- [x] `docs/decisions.md`: D60 with decision, why and rejected options (symlink, login-shell probe for `CODEX_HOME`, plugin marketplaces, `eminor skill install`, replace after confirmation, marker after the frontmatter)
- [x] no code, no tests in this task; commit `docs: specify the agent skill`

### Task 2: Write the skill

**Files:**
- Create: `Skills/eminor/SKILL.md`
- Create: `Skills/eminor/reference.md`

- [x] write `SKILL.md` per "Skill content" (about 150 lines; no marker in the source)
- [x] write `reference.md` per "Skill content" (common options section, one `### eminor <path>` section per command)
- [x] check every example command against `swift run eminor … --help` and a scratch notes folder (`--dir` inside the scratchpad)
- [x] review the `allowed-tools` rules against the syntax confirmed in Task 1 (read-only commands only, exact rules for `doctor`)
- [x] commit `feat: add the eminor agent skill`

### Task 3: Repository tests for the skill files

**Files:**
- Create: `Tests/EMinorCLIKitTests/AgentSkillReferenceTests.swift`
- Create: `Tests/EMinorCLIKitTests/AgentSkillFileTests.swift`

- [x] locate `Skills/eminor/` from `#filePath` as `EMinorVersionTests` does
- [x] load the command tree and options from `--experimental-dump-help` per "Drift guard"; test that a known set of paths and options is found, so an empty dump cannot pass
- [x] parameterized test per command: its options appear in its `reference.md` section (or "Common options"), and the section lists no option the command lacks
- [x] tests over `reference.md` and `SKILL.md`: every mentioned `eminor <path>` (including `Bash(eminor …)` rules) is a known path, and its `--long` options belong to that command
- [x] `SKILL.md` test: frontmatter present, `name: eminor` matches the folder name, `description` is one line of at most 1024 characters, the file has no marker line
- [x] run tests - must pass before task 4

### Task 4: Targets, display paths and marker

**Files:**
- Create: `Sources/EMinorAppCore/AgentSkillAgent.swift`
- Create: `Sources/EMinorAppCore/AgentSkillTarget.swift`
- Create: `Sources/EMinorAppCore/AgentSkillMarker.swift`
- Create: `Tests/EMinorAppCoreTests/AgentSkillTargetTests.swift`
- Create: `Tests/EMinorAppCoreTests/AgentSkillMarkerTests.swift`

- [x] implement `AgentSkillTarget.targets(homeDirectory:codexHome:isPresent:)`, `codexHome(environmentValue:homeDirectory:)` and `displayPath(homeDirectory:)`
- [x] implement `AgentSkillMarker.marked(_:version:)` and `isMarked(_:)` without line splitting
- [x] parameterized tests for targets: Claude only, Codex only, both, neither → Claude; custom Codex home
- [x] parameterized tests for `codexHome`: nil, empty, relative, `~/x`, absolute → used as is only when absolute
- [x] tests for `displayPath`: inside home → `~/…`; outside home → absolute; a sibling sharing the home path as a string prefix (`/Users/al` vs `/Users/alex/…`) → absolute
- [x] marker tests (`expectSameBytes`): LF and CRLF text, with and without a final line break; `isMarked` true for marked text (including trailing blank lines), false for unmarked text and for a marker that is not on the last line
- [x] run tests - must pass before task 5

### Task 5: Inspect the destination

**Files:**
- Create: `Sources/EMinorAppCore/AgentSkillDestinationState.swift`
- Create: `Sources/EMinorAppCore/AgentSkillInstaller.swift`
- Create: `Tests/EMinorAppCoreTests/AgentSkillInstallerTests.swift`

- [x] implement `AgentSkillInstaller.init` and internal `inspect(_:)` per "Install flow" step 2
- [x] parameterized table test (like `inspectClassifiesTheLinkPath`): absent, marked folder → `ours`; unmarked folder, folder without `SKILL.md`, `SKILL.md` that is not valid UTF-8, plain file, dangling link, link to a marked folder → `foreign`
- [x] run tests - must pass before task 6

### Task 6: Stage, move and report

**Files:**
- Create: `Sources/EMinorAppCore/AgentSkillInstallError.swift`
- Create: `Sources/EMinorAppCore/AgentSkillSkipReason.swift`
- Create: `Sources/EMinorAppCore/AgentSkillSkip.swift`
- Create: `Sources/EMinorAppCore/AgentSkillInstallReport.swift`
- Modify: `Sources/EMinorAppCore/AgentSkillInstaller.swift`
- Modify: `Tests/EMinorAppCoreTests/AgentSkillInstallerTests.swift`

- [x] implement `install(into:)` per "Install flow" steps 1 and 3–6, with the default `makeStagingDirectory`
- [x] tests: fresh install copies both files and `SKILL.md` ends with the versioned marker; an `ours` copy is replaced and stale files are gone; two targets are both installed; a missing `skills/` is created; `needsAttention` false when all installed, true when one is skipped
- [x] tests: a `foreign` occupant is skipped and left byte for byte, and staging is never called for it; a missing source folder and a `SKILL.md` that is not valid UTF-8 throw `sourceMissing`
- [x] permission tests with `@Test(.enabled(if: getuid() != 0))`, cleaned up with `restorePermissions`: an unreadable (`0o000`) `reference.md` throws `sourceMissing`; a read-only `skills/` (`makeReadOnly`) gives `writeFailed`, with the old copy byte for byte when replacing and no destination when fresh; in both, the injected staging directories live under a test-owned parent that is empty afterwards
- [x] race tests through a recording `makeStagingDirectory` (runs after inspection): replacing the `ours` copy with a foreign folder → closure called exactly once, swapped back, `foreignSkill`, the foreign folder intact at the destination; creating a folder at an `absent` destination → `foreignSkill`, that folder untouched
- [x] run tests - must pass before task 7

### Task 7: Installation facade

**Files:**
- Create: `Sources/EMinorAppCore/AgentSkillInstallation.swift`
- Create: `Tests/EMinorAppCoreTests/AgentSkillInstallationTests.swift`

- [x] `AgentSkillInstallation`: resolves the source in the bundle, resolves the Codex home from the raw `CODEX_HOME` value, checks which agents are present, runs the installer off the calling actor (`@concurrent`)
- [x] tests: a fake bundle in a temporary root installs into the expected targets for a home with `.claude`, with `.codex`, with both, with neither, and with an absolute `CODEX_HOME`; a bundle without the skill throws `sourceMissing`
- [x] run tests - must pass before task 8

### Task 8: Bundle the skill and add the menu item

**Files:**
- Modify: `project.yml`
- Modify: `App/MenuBarContent.swift`
- Modify: `App/AppController.swift`
- Create: `App/AgentSkill+Text.swift`
- Modify: `docs/app-checklist.md`

- [x] `project.yml`: add `- path: Skills`, `type: folder`, `buildPhase: resources` to the `EMinor` target's `sources`, so the skill lands at `Contents/Resources/Skills/eminor`
- [x] menu item "Install Agent Skill…" under "Install Command-Line Tool…" in Tools
- [x] `AppController`: keep the version read in `init` as a property; `installAgentSkill()` reads `CODEX_HOME`, runs `AgentSkillInstallation`, shows the alert per "Alert"; `sourceMissing` → failure alert
- [x] `App/AgentSkill+Text.swift`: agent names, skip reason texts and the `sourceMissing` text; all strings `String(localized:)`
- [x] `docs/app-checklist.md`: rows for fresh install (Claude, Codex, both, neither), reinstall, a foreign `eminor` skill, the alert's hints
- [x] `make project` and `xcodebuild -scheme EMinor -configuration Debug build` succeed; the built app contains `Contents/Resources/Skills/eminor/SKILL.md`

### Task 9: Verify acceptance criteria

- [x] every requirement in Overview and Technical Details is implemented
- [x] `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests App` pass
- [x] the app builds and contains the skill; checklist walk-through (skipped - manual, left for the maintainer)

### Task 10: [Final] Update documentation

- [x] `docs/architecture.md`: list the `AgentSkill*` types in `EMinorAppCore`, the bundled skill resource, and `Skills/` wherever top-level folders are listed
- [x] `docs/README.md`: mention the agent skill next to the CLI installation
- [x] `README.md`: status line and an "Agent skill" paragraph (what it does, menu item, reinstall after updates, uninstall by removing the skill folder)
- [x] `AGENTS.md`: `Skills/eminor/reference.md` and `SKILL.md` change with the CLI spec; the drift guard enforces it
- [x] `Tests/AGENTS.md`: the injected, recording staging directory used by the installer tests
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator at completion)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- In a new Claude Code session, ask "what's in my inbox note" and "add buy milk to my inbox": the skill triggers, read commands run without a prompt, `note append` asks for permission
- Ask Claude Code to delete a note: it asks before `note rm`
- In a new Codex session: a read, a write (`note append`; expect a sandbox escalation request) and `note open` (control socket)
- Check whether a running Codex or Claude Code session picks up the freshly installed skill without a restart; adjust the alert text if the hint is unnecessary
- Remove `~/.local/bin/eminor`, then ask again: the agent points the user to "Tools ▸ Install Command-Line Tool…"
