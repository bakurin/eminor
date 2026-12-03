---
worth: yes
where: Tests/EMinorAppCoreTests/TestSupport.swift:65
added: 2026-12-03
---
# app core tests hang when the cooperative thread pool is narrow

In CI run 47152135272 (3-core `xcode-27` runner) about a hundred tests in `EMinorAppCoreTests` stalled at the same moment across 28 suites (`EditorSession*`, `SwitcherModel*`, `SettingsController*`, `StylingPipelineTests`, `PreviewPipelineTests`), and nothing ran until the job was cancelled 19 minutes later. The other three test targets passed. The next run on the same code passed, so CI fails intermittently.

It reproduces every time locally with a one-thread pool:

```sh
LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test --filter EMinorAppCoreTests
```

`GatedFileAccess`, `GatedStyler` and `GatedRenderer` hold a call with `DispatchSemaphore.wait()` inside a synchronous method (`FileAccessCoordinating`, the styler and renderer closures), so a held call blocks a cooperative thread. Their suites are `.serialized`, but suites run in parallel; once held calls occupy every pool thread, the task that would release them never runs. The pool is as wide as the CPU count, so 11 cores hide it and 3 cores expose it.

Production has the same shape for the store: `NSFileCoordinator` blocks while another process holds coordination (iCloud downloads, other editors), and the store runs it on the cooperative pool. Styling and rendering are CPU-bound and do not wait on anything, so only the tests block there.
