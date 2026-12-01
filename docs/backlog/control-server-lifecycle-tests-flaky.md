---
worth: later
where: Tests/EMinorCoreAppleTests/ControlServerLifecycleTests.swift
added: 2026-12-01
---
# control server lifecycle tests fail intermittently

During the folder watching branch's validation, one of ten full `swift test` runs failed `serverAnsweringPingWithAnErrorStillCountsAsRunning` and `secondServerFailsAndLeavesTheFirstWorking` in `ControlServerLifecycleTests`. Both passed on rerun and the branch does not touch the control server.

Not investigated. A full parallel run under load is the only known trigger, so a timing assumption in the server start or ping path is the first suspect.
