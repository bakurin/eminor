---
worth: yes
where: Tests/EMinorAppCoreTests/SettingsControllerWriteTests.swift:230
added: 2026-11-27
---
# settings write refusal test hangs intermittently

`swift test` hung once in `EMinorAppCoreTests` on `aFileThatCannotBeEditedIsRefusedAndLeftAlone`: the run made no progress for about 8 minutes and had to be killed. The log's last lines were the cases for `inactiveOpacity` with `{"version": 99}` starting, with `AppControlHandlerTests` finishing alongside. The same code passed on four other runs that day, before and after, so it is intermittent. It surfaced while running `make check` per commit when squashing the panel window options branch (`3cd72af`, same `Sources/` and `Tests/` as `d7a73ae`).

Not investigated. Places to start: the suite is `@MainActor` and `.serialized`, and each case calls `fixture.launch(with:)`, which reloads through `SettingsController` with a `ManualClock`. A wait that depends on a debounce tick or on the reload chain finishing could block forever. A hang in a suite without a time limit stalls the whole test run, so adding `.timeLimit` to the suite would at least make it fail fast.
