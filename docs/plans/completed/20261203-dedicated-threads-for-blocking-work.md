# Run blocking work on dedicated threads

## Overview

- `EMinorAppCoreTests` can deadlock when the Swift concurrency thread pool is narrow: CI run 47152135272 on a 3-core runner stalled about a hundred tests for 19 minutes (`docs/backlog/app-core-tests-hang-on-narrow-thread-pool.md`)
- Cause: `GatedFileAccess`, `GatedStyler` and `GatedRenderer` hold a call with `DispatchSemaphore.wait()` inside a synchronous method that runs on a cooperative pool thread. Suites run in parallel, so once held calls occupy every pool thread, the task that would release them never runs. `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test --filter EMinorAppCoreTests` hangs every time; the other three test targets pass under it
- Production has the same shape: `FolderStore` calls `NSFileCoordinator` through the synchronous `FileAccessCoordinating` on the pool, and coordination blocks while another process (iCloud, another editor) holds the file
- Fix: a small Linux-safe executor backed by one dedicated thread. `FolderStore` runs its actor on one, and `StylingPipeline` / `PreviewPipeline` run their background parse on one. Blocking or long synchronous work then occupies its own thread, never the shared pool
- CI runs the test suite a second time with a one-thread pool, so a future blocking call on the pool hangs CI deterministically instead of intermittently

## Context (from discovery)

- `Sources/EMinorCore/FolderStore.swift`: `public actor FolderStore` with the default executor; coordinated file access goes through `FileOperations` and `FileAccessCoordinating`. `pathsWithUnresolvedConflicts` (`FolderStore+ConflictVersions.swift`) is `nonisolated` and stays on the pool: the version lookup does not coordinate and returns promptly
- `Sources/EMinorAppCore/StylingPipeline.swift`, `PreviewPipeline.swift`: `@MainActor` classes; the background path calls the injected synchronous closure from a `@concurrent` static function inside a `Task` created on the main actor; `styleNow` / `renderNow` call the same closure synchronously on the main actor, so the closure stays synchronous
- `Tests/EMinorAppCoreTests/TestSupport.swift`: the three gated fakes; comments say "a held call blocks a cooperative thread"
- Store and pipeline construction sites are unchanged: neither `init` gets a new parameter
- `Tests/AGENTS.md` and `docs/architecture.md` ("Concurrency model") describe the current behaviour; next decision number is D65
- `EMinorCore` must build on Linux with Foundation and `swift-markdown` only: `Thread`, `NSCondition` and `Thread.qualityOfService` exist in swift-corelibs-foundation; `SerialExecutor`, `TaskExecutor`, `UnownedJob.runSynchronously(isolatedTo:taskExecutor:)` and `withTaskExecutorPreference` are standard library

## Development Approach

- **testing approach**: TDD with deterministic assertions: each fix starts with a test that records which thread the work ran on and fails as an assertion (not a hang) before the change. The hang itself is the recorded red state of the strict-pool run (backlog item)
- every commit leaves `main` green: partial strict-pool runs before the pipeline task skip the pipeline suites
- small, focused commits (`feat:`, `fix:`, `test:`, `docs:`, `chore:`); docs that describe the changed behaviour land in the same commit as the change
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
- **CRITICAL: all tests must pass before starting next task** (`swift build`, `swift test`, `make lint`; `make app` when app-facing code changes)
- **CRITICAL: update this plan file when scope changes during implementation**
- no `DispatchQueue` in new code; `@unchecked Sendable` only on the executor's lock-guarded state, with a comment explaining why it is safe

## Testing Strategy

- **executor tests**: order, single dedicated thread, never the caller's thread, actor isolation, task-executor preference, thread exit after release (through an internal exit hook, no sleeping)
- **placement tests**: the store's coordinated access runs on the store's thread (`RecordingFileAccess` records the thread name); the pipelines' background parse runs on the pipeline's thread (recorded inside the styler/renderer closure, compared with the pipeline thread's name)
- **strict-pool run**: `make test-strict` (`LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test`) for all targets, locally and in CI; timing and repeatability measured before it goes into CI
- no e2e/UI tests in this project; the app is built and checked by hand (Post-Completion)

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- keep the plan in sync with the work

## Solution Overview

- `ThreadExecutor` (`EMinorCore`): a `final class` conforming to `SerialExecutor` and `TaskExecutor`. It owns one `Thread` at user-initiated quality of service that takes jobs from a FIFO queue guarded by an `NSCondition` and runs each with `runSynchronously(isolatedTo:taskExecutor:)`; the thread is serial, so both isolation claims hold for every job
- `FolderStore` creates its own `ThreadExecutor` and returns it from `nonisolated var unownedExecutor`: every actor-isolated method, including the synchronous file coordination inside it, runs on the store's thread
- `StylingPipeline` and `PreviewPipeline` each own a `ThreadExecutor` and call their existing `@concurrent` parse / render inside `withTaskExecutorPreference(executor)`. Calling the closure directly inside the preference scope would inherit the task's main-actor isolation and parse on the main thread; a `@concurrent` function honours the preference. `styleNow` / `renderNow` stay synchronous on the caller
- Why a thread per store and per pipeline: the app holds one store and two pipelines, the CLI one store per process; a thread costs far less than a starved pool, and per-instance threads keep each actor's serial order without a shared queue
- Rejected: async closures in the pipelines (breaks the synchronous `styleNow` / `renderNow` used on a note switch); an async `FileAccessCoordinating` (the coordinator would still block a thread somewhere); `swift test --no-parallel` in CI (slower, hides the cause, local runs on low-core Macs still hang); a `DispatchSerialQueue` executor (Dispatch stays out of `EMinorCore`, and its executor conformance on Linux is not something to rely on); a time-limited starvation test (a starved pool cannot run the time limit's task, so it hangs instead of failing)

## Technical Details

- `ThreadExecutor`:
  - `init(name: String)` starts the thread with that name and `qualityOfService = .userInitiated`; an internal `init(name:onExit:)` lets tests observe the thread ending
  - `enqueue(_ job: consuming ExecutorJob)` appends `UnownedJob(job)` and signals; jobs run in enqueue order
  - lifetime: the shared state holds a strong reference to the executor while its queue is non-empty (set on enqueue into an empty queue, cleared outside the lock when the thread finds the queue empty). `deinit` can therefore only run with an empty queue: it marks the state closed and signals, and never waits for the thread, because the last release can happen on that very thread. The thread exits when the state is closed and empty
  - unowned references use the plain (`ordinary`) initialisers; `checkIsolated` is not overridden
  - state (queue, closed flag, retained executor) lives in a separate final class guarded by `NSCondition`, marked `@unchecked Sendable` with a comment: every access holds the condition's lock
- `FolderStore`: `nonisolated let executor = ThreadExecutor(name: "EMinor.FolderStore")`, `nonisolated var unownedExecutor: UnownedSerialExecutor { executor.asUnownedSerialExecutor() }`; the type's doc says coordinated reads, writes and moves run on the store's own thread
- pipelines: `private let executor = ThreadExecutor(name: …)`, captured as a local before the `Task` (the task holds the pipeline weakly); `await withTaskExecutorPreference(executor) { await Self.parse(text, with: style) }`
- `make test-strict`: `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test` (no `--skip-build`), listed in `.PHONY` and `make help`; CI adds a "Test on a one-thread pool" step after "Test"

## What Goes Where

- **Implementation Steps**: code, tests, Makefile, workflows, docs in this repository
- **Post-Completion**: watching CI on GitHub, a manual check of the app

## Implementation Steps

### Task 1: `ThreadExecutor` in `EMinorCore`

**Files:**
- Create: `Sources/EMinorCore/ThreadExecutor.swift`
- Create: `Tests/EMinorCoreTests/ThreadExecutorTests.swift`

- [x] write tests first (thread identity is read in synchronous helpers, since `Thread.current` is unavailable in async code): tasks created in sequence with `Task(executorPreference:)` record into a `Mutex<[Int]>` in creation order; an actor whose `unownedExecutor` is the executor records the thread name from its methods and it is the executor's thread, not the test's; a `@concurrent` function under `withTaskExecutorPreference` runs on the executor's thread; releasing the executor (`var executor: ThreadExecutor? = …; executor = nil` after every task finished) ends the thread, observed through the internal `onExit` hook yielding to an `AsyncStream`
- [x] implement `ThreadExecutor` per Technical Details, with `///` docs on the public API (contract only)
- [x] check nothing in it is Darwin-only (`Thread`, `NSCondition`, standard library executors only)
- [x] run `swift test --filter ThreadExecutorTests`, the full suite and `make lint`

### Task 2: `FolderStore` on its own thread

**Files:**
- Modify: `Sources/EMinorCore/FolderStore.swift`
- Modify: `Tests/EMinorCoreTests/TestSupport.swift` (`RecordingFileAccess` records the thread name)
- Modify: a store test file in `Tests/EMinorCoreTests/`
- Modify: `docs/architecture.md`

- [x] write the test first: a store's coordinated read, write and move run on a thread named like the store's executor, never the test's thread; it fails before the change
- [x] give `FolderStore` its executor and `unownedExecutor`; update the type's `///` doc (coordinated access runs on the store's thread)
- [x] update `docs/architecture.md` "Concurrency model" for the store in the same commit
- [x] run the full suite, `make lint`, and `LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 swift test --skip StylingPipelineTests --skip PreviewPipelineTests` (store-held suites no longer hang)

### Task 3: Pipelines parse on their own thread

**Files:**
- Modify: `Sources/EMinorAppCore/StylingPipeline.swift`
- Modify: `Sources/EMinorAppCore/PreviewPipeline.swift`
- Modify: `Tests/EMinorAppCoreTests/StylingPipelineTests.swift`
- Modify: `Tests/EMinorAppCoreTests/PreviewPipelineTests.swift`
- Modify: `Tests/EMinorAppCoreTests/TestSupport.swift` (fakes record the thread; comments)
- Modify: `Tests/AGENTS.md`, `docs/architecture.md`
- Delete: `docs/backlog/app-core-tests-hang-on-narrow-thread-pool.md`

- [x] write the tests first: the background parse and render run on a thread named like the pipeline's executor, recorded inside the styler/renderer closure; they fail before the change
- [x] run the `@concurrent` parse / render inside `withTaskExecutorPreference` on a per-pipeline `ThreadExecutor`; `styleNow` / `renderNow` unchanged
- [x] update the gated fakes' comments and `Tests/AGENTS.md`: a held call blocks the store's or pipeline's own thread, not the pool; re-justify `.serialized` per suite
  - ⚠️ the 17 `.serialized` suites keep the trait: its only documented reason (a held call blocking a pool thread) is gone, but removing it changes how the suites run and belongs in its own change; the docs no longer give the old reason
- [x] update `docs/architecture.md` for the pipelines; `git rm` the backlog item in this commit
- [x] run the full suite, `make lint`, `make app`, and the full strict-pool run (all four targets pass)

### Task 4: Strict-pool run in `make` and CI

**Files:**
- Modify: `Makefile`
- Modify: `.github/workflows/ci.yml`, `.github/workflows/release.yml`
- Modify: `docs/releasing.md`

- [x] add `make test-strict` per Technical Details
- [x] measure wall-clock time of `make test` and `make test-strict`, and run `make test-strict` 5 times; record results here. If real-time tests (control-client timeout, watcher smoke tests) are marginal under one thread, skip them in the strict run with a stated reason or widen their deadlines
  - measured on an 11-core Mac after a build: `make test` 18 s; `make test-strict` 36, 33, 33, 34, 33 s, all four targets passing every time, no real-time test marginal, so nothing is skipped and `timeout-minutes` stays at 30
- [x] add the "Test on a one-thread pool" step after "Test" in both workflows (kept in sync); raise `timeout-minutes` only if the measurements call for it, with the reason in the commit body
- [x] mention the step in `docs/releasing.md`

### Task 5: Verify acceptance criteria

- [x] `make test-strict` passes for all four targets
- [x] `swift build`, `swift test`, `make lint` and `make app` pass
- [x] no `DispatchQueue` added; the only `@unchecked Sendable` is the executor state, with its comment
- [x] `EMinorCore` still has no Darwin-only API (diff read against the AGENTS.md list)

### Task 6: [Final] Decision and rules

- [x] `docs/decisions.md`: D65 "Blocking work runs on dedicated threads" (decision, why, trade-offs including thread priority and the conflict-version lookup staying on the pool, rejected alternatives)
- [x] `AGENTS.md` Concurrency: synchronous work that can block or run long goes to a `ThreadExecutor`, never the shared pool; `make test-strict` must pass
- [x] move this plan to `docs/plans/completed/`

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**Manual verification**:
- after pushing, watch CI: both test steps pass; note the extra time the strict run adds
- run the app (`make run`): typing restyles as before, Preview renders, switching notes is instant, a note changed by the CLI reloads
- with a notes folder in iCloud Drive, open a note that is still downloading: the panel stays responsive while the store waits
