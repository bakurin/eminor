---
worth: yes
where: Tests/EMinorAppCoreTests/ManualClockTests.swift:33
added: 2026-12-01
---
# ManualClock tests can hang forever under parallel load

`sleepersResumeInDeadlineOrder` hung a full `swift test` run for over an hour while squashing the folder watching branch (commit `f9446c4`, whose `EMinorAppCore` and its tests are identical to `main`). A stack sample showed every thread idle, an async wait that never resumes, and the log showed the test starting with no result while about 1000 later lines were flushed.

Cause: each task reads `clock.now` inside its body, and two `Task.yield()` calls do not guarantee the body has run before `clock.advance(by:)`. Under load `early` starts after the first advance, gets a deadline of 2 s instead of 1 s, and the test awaits `early.value` before the second advance, so it waits forever. `sleeperResumesOnlyWhenAdvancedPastItsDeadline` (line 8) has the same shape with a single `Task.yield()`.

Fix: compute each deadline before creating its task (`let deadline = clock.now.advanced(by: .seconds(1))`), so a late `sleep(until:)` call finds the deadline already reached and resumes at once. Check the other `ManualClock` users for the same pattern while there.

`settings-write-refusal-test-hangs.md` may be this same hang: the output is buffered, so the last lines of a hung run's log name whichever tests flushed last rather than the one that is stuck.
