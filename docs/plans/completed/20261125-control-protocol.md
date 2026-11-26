# Control protocol: types, socket server and CLI UI commands

## Overview

- Implements `docs/spec/control-protocol.md` v1 everywhere except inside the app, which does not exist yet:
  - the protocol's Codable types and command parsing in `EMinorCore`
  - a reusable Unix-socket server and client in `EMinorCoreApple`
  - the CLI UI commands `panel show|hide|toggle`, `note open <ref>` and `note new --open`, with `--socket`, `EMINOR_SOCKET`, launching the app and retrying
- The app slice only supplies a handler (`ControlHandling`) that maps the typed commands to the panel and editor. The transport, framing, limits, peer check and socket lifecycle are finished and tested here
- Open questions resolved while planning:
  - `note.new` is not a protocol command. `eminor note new --open` creates the note through the core, then sends `note.open` with its full `id`
  - no event feed in v1; it stays under "Later" in `vision.md`
- Out of scope:
  - the app's `ControlHandling` implementation and calling the server from the app: app slice
  - `eminor` inside the app bundle and the `~/.local/bin` symlink: app slice
  - UI commands on Linux: there is no app there, so they fail with `app_unreachable`

## Context (from discovery)

- Specs: `docs/spec/control-protocol.md` (transport, framing, messages, error codes, server lifecycle), `docs/spec/cli.md` (Global options, Socket resolution, UI commands, Errors, Exit codes, Error codes, `note new --open`), `docs/spec/settings.md` (`--socket` / `EMINOR_SOCKET` are CLI only; the app's socket path is fixed in v1)
- `docs/architecture.md` places the `ControlProtocol` types in `EMinorCore`, the socket client in `EMinorCLIKit` and `ControlServer` in the app. This plan moves the transport (client and server) to `EMinorCoreApple`, so the server can be tested with SwiftPM and the server's startup check can reuse the client (recorded as a decision in Task 1)
- Existing pieces reused:
  - `JSONValue` (Codable, keeps unknown fields), the `Output` JSON encoder (sorted keys, pretty-printed)
  - `CLIContext` (every outside effect is injected), `CLIError` (code, message, exit code), `EMinorCommand` and `GlobalOptions`
  - `CLITestHarness`, `withTemporaryRoot`, `SeededGenerator`
- The `~` and relative-path rules for `--dir` live in the private `NotesRoot.directory(at:givenBy:context:)`, which assumes a directory and words its messages for the notes folder
- `EMinorCommand` requires `global: GlobalOptions`, which carries `--dir`. UI commands other than `note new --open` must not accept `--dir`. `GlobalOptionsTests` has a `ProbeCommand: EMinorCommand`
- `CLIError.Code` has no `app_unreachable` yet, and exit code 3 is not produced anywhere
- `EMinorTestSupport` has no dependencies yet, so it cannot see `ControlHandling`
- `EMinorCoreApple` wraps its sources in `#if canImport(Darwin)`. `EMinorCLIKit` and its tests guard Apple-only code with `#if os(macOS) || os(iOS)`, matching the dependency condition in `Package.swift`
- Darwin behaviour, checked on this Mac:
  - `sockaddr_un.sun_path` is 104 bytes, including the terminating NUL
  - `connect` gives `ENOTSOCK` for a regular file and `ECONNREFUSED` for a stale socket
  - a reply reaches the client even when the server closes with unread input
- `withTemporaryRoot` paths under `/private/var/folders/…`, plus `home/Library/Application Support/EMinor/eminor.sock`, exceed the 104-byte limit, so socket tests need a short directory

## Development Approach

- **testing approach**: Regular (code first, then tests within the same task)
- complete each task fully before moving to the next
- make small, focused changes
- **CRITICAL: every task MUST include new/updated tests** for code changes in that task
  - tests are not optional - they are a required part of the checklist
  - write unit tests for new functions/methods
  - write unit tests for modified functions/methods
  - add new test cases for new code paths
  - update existing test cases if behavior changes
  - tests cover both success and error scenarios
- **CRITICAL: all tests must pass before starting next task** - no exceptions
- **CRITICAL: update this plan file when scope changes during implementation**
- run tests after each change
- Task 1 records the planning decisions in the specs. A rule that changes later is updated in the task that changes it (AGENTS.md)
- Task 7 is refactoring only, as two `refactor:` commits, with every existing test passing

## Testing Strategy

- **unit tests**: required for every task (see Development Approach above)
- Swift Testing; table-driven cases as `@Test(arguments:)`
- **Protocol types** (`EMinorCoreTests`): request parsing per error code, the spec's message examples, unknown fields ignored, response encoding compared after decoding plus one byte-exact case
- **Socket code** (`EMinorCoreAppleTests`, wrapped in `#if canImport(Darwin)`):
  - a real server and client on a socket in `withShortTemporaryDirectory` (new in `EMinorTestSupport`: `mkdtemp` under `/tmp`, removed afterwards)
  - raw-socket tests send malformed, oversized and half-closed input
  - the peer check is tested by giving the server an expected UID other than the caller's
- **Timeouts:** `poll` and Dispatch timers cannot take an injected clock, so timeout tests wait on real time. This is the one exception to "tests never sleep":
  - every timeout is an initialiser parameter or a `CLIContext` value: the server's idle and startup-check timeouts, the client's reply timeout, the CLI's reply and ping timeouts
  - only the tests that check a timeout set it short (tens of milliseconds); every other test keeps the defaults, so it does not flake under parallel `swift test`
- **Handlers that hang:** `RecordingControlHandler` can hold a command until the test releases it, for `stop()` during handling, a handler slower than the idle timeout, and reply timeouts
- **CLI UI commands** (`EMinorCLIKitTests`, wrapped in `#if os(macOS) || os(iOS)`):
  - end to end through `CLITestHarness`, against a real `ControlServer` with `RecordingControlHandler`
  - the harness root comes from `withShortTemporaryDirectory`, so the default socket path under the test home fits in `sun_path`, and launch tests run on the default path
  - `CLIContext` supplies app launching and the pause between retries. Tests count launches and never pause: the pause is a no-op, and a launch fake can start the server
  - tests assert the exit code, stdout, stderr and the commands the handler received
- No test uses the real `~/Library/Application Support/EMinor` directory or launches the real app
- No e2e tests: no UI in this slice
- Commands: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`

## Progress Tracking

- mark completed items with `[x]` immediately when done
- add newly discovered tasks with ➕ prefix
- document issues/blockers with ⚠️ prefix
- update plan if implementation deviates from original scope
- keep plan in sync with actual work done

## Solution Overview

```
eminor panel toggle
  → PanelToggleCommand → AppConnection (EMinorCLIKit)
      → ControlClient.send (EMinorCoreApple) ──unix socket──► ControlServer → ControlConnection (EMinorCoreApple)
          unreachable on the default path                      → ControlCommand.parse (EMinorCore)
            → context.launchApp()                              → ControlHandling.handle (app; a fake in tests)
            → ping every 100 ms while unreachable, 30 tries
            → send once more
      ← ControlResponse → CLIError mapping / Output            ← one reply line, connection closed
```

- **Core owns the meaning, Apple layer owns the wire.** `EMinorCore` turns a request line into `ControlCommand` or a `ControlError`, and turns results and errors into the reply line. Other Swift frontends and tests share these types. `EMinorCoreApple` does only socket I/O
- **POSIX sockets, bridged with Dispatch at the edge** (AGENTS.md allows `DispatchQueue` for sockets). Network.framework's `NWListener` with a Unix endpoint was considered and rejected: it does not expose the peer's credentials, so the spec's `getpeereid` check would be impossible
- **An event-driven server with one owner per descriptor.**
  - The listener and every connection use `DispatchSource` read/write sources on non-blocking descriptors, so no thread blocks on a socket
  - Each connection is a `ControlConnection` that owns its descriptor and moves through `reading` → `handling` → `writing` → `closed` under a `Mutex`
  - The descriptor is closed exactly once: in the cancel handler of the last source watching it, or directly by `stop()` while the connection is `handling`, when nothing watches it
  - Sources are never suspended, since a suspended source does not run its cancel handler
- **A non-blocking client with one deadline.**
  - A CLI request is one short exchange: connect, write, shut down writing, read one line. Each step loops under `poll` against one deadline, set when `send` starts
  - The work runs on its own queue per `send`, resumed through a continuation
  - A request in flight is not cancelled; its deadline bounds it
- **No signal on a dead peer.** Every socket sets `SO_NOSIGPIPE`, and `EPIPE` or `ECONNRESET` are reported as a closed connection, never as a crash
- **The server never removes a file it did not create, except a stale socket.** At startup, a path that is not a socket makes startup fail. A socket that refuses connections is stale and is replaced. A socket that accepts the connection belongs to another instance
- **The CLI connects first and launches second, and only on the default path.** The app always listens on the default path. So with `--socket` or `EMINOR_SOCKET` set, an unreachable socket fails at once instead of launching an app that cannot answer there. `panel.hide` never launches the app: an app that is not running shows no panel
- **No request is sent twice.** Retries are `ping`s, and only while the socket is unreachable. A request that timed out is not resent, because `panel.toggle` is not idempotent

## Technical Details

### `EMinorCore` (public, documented with `///`)

- `ControlProtocol`: `version = 1`, `maximumRequestSize = 1_048_576` (bytes before the `\n`; enforced by the transport)
- `ControlError` with a nested `Code`: `bad_request`, `unsupported_version`, `unknown_command`, `invalid_argument`, `not_found`, `ambiguous`, `internal`, plus `unknown(String)` so a client can read codes from newer servers. Fields `code` and `message`
- `ControlCommand`: `ping`, `panelShow`, `panelHide`, `panelToggle`, `noteOpen(ref: String)`. `ControlCommand.parse(_ request: Data) throws(ControlError)` applies these rules in order:
  1. not UTF-8, not a JSON object, or `v`/`cmd` missing or of the wrong type → `bad_request`
  2. `v` higher than `version` → `unsupported_version`; `v` below 1 → `bad_request`
  3. `cmd` not known → `unknown_command`
  4. `args` present but not an object, or a required argument missing or of the wrong type (`note.open` without a string `ref`, or with an empty one) → `invalid_argument`
  - unknown fields in the request and in `args` are ignored
- `ControlCommand.requestLine`: the client side, encoding `{"args":{…},"cmd":…,"v":1}\n`
- `ControlResult`: `ping(app: String)`, `panel(isVisible: Bool)`, `noteOpened(id: NoteID?, path: NotePath)`, encoded to the spec's result objects (`protocol` is filled from `ControlProtocol.version`)
- `ControlResponse`: `success(JSONValue)` / `failure(ControlError)`
  - `line` encodes one JSON object and `\n`, with sorted keys and `.withoutEscapingSlashes`
  - `parse(_:) -> ControlResponse?` decodes on the client; `nil` means the reply does not follow the spec
- `ControlHandling: Sendable` protocol: `func handle(_ command: ControlCommand) async throws(ControlError) -> ControlResult`. The typed throw means the app maps its own errors (`StoreError` → `not_found`, `ambiguous`, `internal`); the server does not catch other errors

### `EMinorCoreApple` (all sources in `#if canImport(Darwin)`)

- `UnixSocket` (internal): POSIX wrapper
  - every descriptor is non-blocking, close-on-exec and has `SO_NOSIGPIPE`
  - `listen(at:)` binds, sets the file mode to `0600` with `chmod` on the path right after `bind`, then calls `listen(fd, SOMAXCONN)`; the peer check closes the window before the `chmod`
  - also `connect(to:)`, `accept()` (returns `nil` on `EAGAIN`), `peerUID()` (`getpeereid`) and `shutdownWriting()`
  - a path whose UTF-8 form is longer than 103 bytes fails as `pathTooLong`
  - `EPIPE` and `ECONNRESET` surface as a closed connection
- `ControlServer` (public, `Sendable`, state in a `Mutex`):
  - `init(socketURL:handler:idleTimeout: = .seconds(5), startupCheckTimeout: = .seconds(1), allowedUID: = getuid())`
  - `start() async throws(ControlServerError)`:
    - creates the parent directory with `0700` when it is missing. An existing directory keeps its permissions
    - when a file exists at the path, it checks it with a `ping` through `ControlClient` (`startupCheckTimeout`):

      | Outcome | Result |
      |---|---|
      | not a socket | `.pathOccupied` |
      | `.unreachable` (stale) | the socket is removed and replaced |
      | any reply, success or error | `.anotherInstanceRunning` |
      | `.timedOut`, `.connectionClosed`, `.invalidReply`, `.connectFailed` | `.socketInUse` |

    - then binds (`.pathTooLong`, `.listenFailed`) and starts the listener source, which accepts in a loop until `EAGAIN` on every event
  - `stop() async`:
    - cancels the listener and closes every open connection without a reply
    - waits for their cancel handlers
    - removes the socket file only if it is still the socket this server created (same device and inode)
- `ControlConnection` (internal `final class`, `Sendable`, state in a `Mutex`): one accepted descriptor
  - `reading(readSource, idleTimer)`:
    - a peer with another UID is closed at once without a reply
    - the idle timer restarts on every read, so a client that sends nothing for `idleTimeout` is closed without a reply
    - the request ends at `\n` or when the client shuts down its writing side; bytes after the `\n` are ignored
    - more than `maximumRequestSize` bytes before the end → reading stops and the reply is `bad_request`
    - when the request ends, the read source and the timer are cancelled
  - `handling`:
    - the server parses, then calls the handler in a `Task`; no timer runs, so a slow handler still gets its reply
    - when the `Task` finishes, it checks the state under the lock and drops the reply if the connection is `closed`
  - `writing(writeSource)`: the reply line goes out through a write source. A client that is gone is ignored. The write source's cancel handler closes the descriptor
  - `closed`: from any state, through `stop()`. In `reading` and `writing` it cancels the sources, and their cancel handler closes the descriptor. In `handling` it closes the descriptor directly
- `ControlClient` (public struct): `init(socketURL:replyTimeout: = .seconds(10))`, `send(_ command: ControlCommand) async throws(ControlClientError) -> ControlResponse`
  - one deadline for the whole exchange, set when `send` starts
  - connects, writes the request line (looping under `poll(POLLOUT)` on `EAGAIN` or a partial write), shuts down writing, and reads one reply line under `poll(POLLIN)`
  - runs on its own `DispatchQueue` per call, bridged with `withCheckedContinuation` over `Result<ControlResponse, ControlClientError>`, then `.get()`, so the typed error survives
  - `ControlClientError` cases:

    | Case | When |
    |---|---|
    | `.unreachable` | `ENOENT` or `ECONNREFUSED` |
    | `.connectFailed(errno)` | any other `connect` failure (`ENOTSOCK` for a regular file, `EACCES`, `ENOTDIR`, …) |
    | `.timedOut` | no full reply before the deadline |
    | `.connectionClosed` | the connection ended before a full reply line |
    | `.invalidReply` | the reply is not a spec response |
    | `.pathTooLong` | the socket path does not fit in `sun_path` |

### `EMinorCLIKit`

- `NotesCommand: EMinorCommand` sub-protocol with `var global: GlobalOptions { get }`; its extension provides `isJSONOutput`. Every data and config command conforms to it. `EMinorCommand` itself requires only `isJSONOutput`
- `UserPath` (extracted from `NotesRoot`, Task 7): `~`, `~/…`, absolute and relative paths resolved against the current directory, `~user/…` and an empty value rejected. The caller passes the directory hint and the wording of the error message
- `ControlOptions` option group: `--socket PATH`, `--json`. Used by `panel show|hide|toggle` and `note open`, which do not accept `--dir`
- `note new` gains `--open` and `--socket`. `--socket` without `--open` is a usage error: `--socket needs --open`
- `ControlSocket.resolve` returns the URL and whether it is the default:
  - order: `--socket`, then a non-empty `EMINOR_SOCKET`, then `<home>/Library/Application Support/EMinor/eminor.sock`
  - paths go through `UserPath`; `--socket ""` is `invalid_argument`
- `CLIContext` gains:
  - `launchApp: @Sendable () async throws -> Void`. On macOS, `live()` runs `/usr/bin/open -b app.eminor.EMinor` with `Process`, its stdout and stderr going to `FileHandle.nullDevice`, resuming from `terminationHandler`; a nonzero exit is a failed launch. Elsewhere it fails at once
  - `pauseBeforeRetry: @Sendable () async -> Void`. `live()` waits 100 ms
  - `controlTimeouts: ControlTimeouts` (`reply`, `ping`). `live()` uses 10 s and 1 s
- `AppConnection.send(_:socket:context:) async throws(CLIError) -> JSONValue`, on macOS and iOS (elsewhere it fails at once with `app_unreachable`). It sends the request with the reply timeout, then:
  - `.unreachable` on the default path:
    - `panel.hide` returns `{"visible": false}` without launching
    - any other command launches the app, then pings up to 30 times with the ping timeout and a pause before each try, continuing only while the result is `.unreachable`
    - once a ping is answered, it sends the request once more
    - a ping that fails in any other way stops the retries and is reported as a failed start (see the table)
  - `.unreachable` on an overridden path → `app_unreachable` at once, naming the path
  - any other client error → mapped as below, with no retry
- `CLIError.Code` gains `app_unreachable` (exit 3) and `app_error` (exit 1). The doc comments of `CLI.run` and `CLIError.exitCode` mention exit 3. Mapping:

  | From | CLI code | Exit | Message |
  |---|---|---|---|
  | server `not_found` / `ambiguous` | same code | 2 | the server's message |
  | server `invalid_argument` | `invalid_argument` | 1 | the server's message |
  | server `unknown_command`, `unsupported_version` | `app_error` | 1 | the app and the CLI are different versions; update E Minor |
  | server `bad_request`, `internal`, an unknown code; `.invalidReply`, `.connectionClosed` on the request | `app_error` | 1 | E Minor could not handle the request: …; try again or restart E Minor |
  | `.unreachable` after the retries, a failed launch, `.connectFailed` | `app_unreachable` | 3 | names the socket path and what to check |
  | a retry `ping` that fails other than `.unreachable` | `app_unreachable` | 3 | E Minor started but did not answer; try again |
  | `.timedOut` on the request | `app_unreachable` | 3 | E Minor did not answer in time; the command may still have taken effect |
  | `.pathTooLong` | `invalid_argument` | 1 | the socket path is too long; use a shorter `--socket` path |

  `ambiguous` from the app carries no `candidates`; the CLI prints only the message
- Output of the UI commands:
  - text mode prints nothing on success
  - with `--json`, the protocol's `result` object (`{"visible": …}`, `{"id": …, "path": …}`), printed by `Output` like every other JSON result
  - `note new --open` prints what `note new` prints, after the note has been opened
  - when the open fails, `note new --open` follows the `note rm` precedent for partial results; it exits with the open's exit code, and the note stays on disk:
    - text: the new `id` on stdout, then the error on stderr ("created note <id> but could not open it: …")
    - JSON: the error object also carries `note`, the new note's note object, like `trashed` for `note rm`

## What Goes Where

- **Implementation Steps** (`[ ]` checkboxes): specs, core types, socket server and client, CLI commands, tests, docs
- **Post-Completion** (no checkboxes): checks against the real app once it exists

## Implementation Steps

### Task 1: Record planning decisions in the specs

**Files:**
- Modify: `docs/spec/control-protocol.md`
- Modify: `docs/spec/cli.md`
- Modify: `docs/decisions.md`
- Modify: `docs/architecture.md`

- [x] `control-protocol.md`:
  - remove Open questions
  - framing:
    - the request ends at `\n` or when the client shuts down its writing side
    - the 1 MiB limit excludes the `\n`
    - "a client that sends nothing for 5 seconds" is an inactivity timeout: it restarts on every read and stops once the request is complete
  - the request validation order, and that unknown `args` fields are ignored
  - `note.open` sees every note written before the request was sent
  - client timeouts (10 s for a reply, 1 s for a startup or retry `ping`), and that a client never resends a request that timed out
  - lifecycle:
    - a non-socket file at the path makes startup fail
    - a socket that accepts but does not answer counts as in use
    - `stop` removes only the socket this server created
    - a note that two instances starting at the same moment could each remove the other's socket; LaunchServices prevents that for the app
- [x] `cli.md`:
  - UI command output (text prints nothing; `--json` prints the result object) and the Output table rows
  - `--socket` on `note new` only with `--open`; `--dir` is not accepted by `panel *` and `note open`
  - the connect-first flow: launch only on the default socket path; pings every 100 ms while unreachable, 30 tries; `panel hide` succeeds without launching
  - the `note new --open` failure: the `id` on stdout, then the error; the `note` field in the JSON error object (Errors section, next to `trashed`); the exit code
  - Errors: `ambiguous` from a UI command has no candidates
  - Exit codes: `app_error` in the row for 1, a timeout in the row for 3; `app_error` in Error codes, with the mapping
  - a too-long socket path is `invalid_argument`
- [x] `decisions.md`:
  - D32: control protocol v1 scope (no `note.new`, no event feed)
  - D33: socket transport in `EMinorCoreApple` on POSIX sockets, not Network.framework, because of the peer check
  - D34: `app_error` separate from `app_unreachable`; launching the app only for the default socket path
- [x] `architecture.md`:
  - move the socket client and the `ControlServer` transport into `EMinorCoreApple`, with the app supplying `ControlHandling`
  - update the module table, the "CLI UI command" data flow, and the Concurrency model (an event-driven server with one owner per descriptor, a client with one deadline)
- [x] no code; nothing to test. Re-read the edited specs against this plan's Technical Details

### Task 2: Control protocol types in `EMinorCore`

**Files:**
- Create: `Sources/EMinorCore/ControlProtocol.swift`
- Create: `Sources/EMinorCore/ControlError.swift`
- Create: `Sources/EMinorCore/ControlCommand.swift`
- Create: `Sources/EMinorCore/ControlResult.swift`
- Create: `Sources/EMinorCore/ControlResponse.swift`
- Create: `Sources/EMinorCore/ControlHandling.swift`
- Create: `Tests/EMinorCoreTests/ControlCommandTests.swift`
- Create: `Tests/EMinorCoreTests/ControlResultTests.swift`
- Create: `Tests/EMinorCoreTests/ControlResponseTests.swift`

- [x] add `ControlProtocol`, and `ControlError` with its nested `Code` (including `unknown(String)`)
- [x] add `ControlCommand.parse` with the validation order from Technical Details, and `requestLine` for clients
- [x] add `ControlResult` encoding and `ControlResponse` encoding and parsing (sorted keys, no escaped slashes, one line)
- [x] add the `ControlHandling` protocol
- [x] write tests:
  - every command from the spec parses, and the spec's request example
  - unknown top-level and `args` fields are ignored
  - `requestLine` parses back to the same command
- [x] write tests for each error code: invalid JSON, a non-object, missing or wrong-typed `v`/`cmd`, `v` 0 and 2, unknown `cmd`, `args` not an object, `note.open` without `ref` or with a non-string or empty `ref`, invalid UTF-8
- [x] write tests:
  - the spec's success and error examples round trip
  - `id: null` is written as an explicit `null`
  - one byte-exact response line with a `/` in its path
  - an unknown error code survives parsing
  - a reply without `ok`, or with `ok: true` and no `result`, parses as `nil`
- [x] run `swift build`, `swift test`, format lint - must pass before task 3

### Task 3: Short socket directories and `UnixSocket`

**Files:**
- Modify: `Sources/EMinorTestSupport/TestSupport.swift`
- Create: `Sources/EMinorCoreApple/UnixSocket.swift`
- Create: `Tests/EMinorCoreAppleTests/UnixSocketTests.swift`

- [x] add `withShortTemporaryDirectory` to `EMinorTestSupport`: `mkdtemp` under `/tmp` (importing Darwin or Glibc), symlinks resolved, removed afterwards
- [x] implement `UnixSocket`: non-blocking, close-on-exec, `SO_NOSIGPIPE`; listen (bind, `chmod 0600`, `listen(SOMAXCONN)`); connect; accept (`nil` on `EAGAIN`); `peerUID`; `shutdownWriting`; the 103-byte path check; `EPIPE`/`ECONNRESET` as closed
- [x] write tests:
  - connect, then exchange a line both ways
  - the socket file mode is `0600`
  - `peerUID` equals `getuid()`
  - writing to a peer that has closed reports a closed connection, and the test process survives
- [x] write tests for errors: a 104-byte path; connecting to a missing path (`ENOENT`), to a regular file (`ENOTSOCK`) and to a stale socket file (`ECONNREFUSED`)
- [x] run tests - must pass before task 4

### Task 4: `ControlServer` and `ControlConnection`

**Files:**
- Modify: `Package.swift` (`EMinorTestSupport` depends on `EMinorCore`)
- Create: `Sources/EMinorCoreApple/ControlServer.swift`
- Create: `Sources/EMinorCoreApple/ControlServerError.swift`
- Create: `Sources/EMinorCoreApple/ControlConnection.swift`
- Create: `Sources/EMinorTestSupport/RecordingControlHandler.swift`
- Create: `Tests/EMinorCoreAppleTests/ControlServerTests.swift`

- [x] add `ControlServerError`, plus a minimal `start` and `stop`:
  - `start` creates the directory, binds and starts the listener source, which accepts until `EAGAIN`
  - `stop` closes every connection and the listener, then removes the socket file
  - Task 6 adds the existing-path cases
- [x] implement `ControlConnection` with the state machine from Technical Details:
  - the peer UID check, reading to `\n` or EOF within the limit, and an idle timer that restarts on reads and is cancelled when the request ends
  - the handler in a `Task`, the reply through a write source, and closing in exactly one place
  - `stop()` in every state
- [x] add `RecordingControlHandler` to `EMinorTestSupport`: a `Mutex`-guarded fake that records every command, with scripted results and errors and a "hold until released" mode the test resumes
- [x] write tests over a raw `UnixSocket`:
  - `ping` and `note.open` reach the handler and get its result
  - a handler `not_found` comes back as is
  - invalid JSON gets `bad_request`
  - a request without `\n` followed by shutting down writing is answered
  - bytes after the `\n` are ignored
- [x] write tests for limits and timing:
  - a 1 MiB request plus `\n` is accepted
  - 1 MiB + 1 gets `bad_request` or a reset; the client writes and reads concurrently
  - an idle client is disconnected without a reply (short `idleTimeout`)
  - a handler held longer than a short `idleTimeout` still gets its reply out
  - a silent client does not block a second client
- [x] write tests for failures and shutdown:
  - a peer rejected by `allowedUID` gets no reply, and the handler sees nothing
  - a client that disconnects before the reply leaves the server serving the next client
  - `stop()` returns while a client sits idle, and removes the socket file
  - `stop()` returns while a handler is held; releasing it afterwards writes nothing and does not crash
- [x] run tests - must pass before task 5

### Task 5: `ControlClient`

**Files:**
- Create: `Sources/EMinorCoreApple/ControlClient.swift`
- Create: `Sources/EMinorCoreApple/ControlClientError.swift`
- Create: `Tests/EMinorCoreAppleTests/ControlClientTests.swift`

- [x] implement `send`:
  - one deadline for the whole exchange
  - connect; write in a loop under `poll(POLLOUT)`; shut down writing; read one line under `poll(POLLIN)`; parse with `ControlResponse.parse`
  - a queue per call, bridged through `withCheckedContinuation` over `Result`
- [x] map the failures to the `ControlClientError` cases from Technical Details
- [x] write tests against a `ControlServer`:
  - success and error responses come back parsed
  - the handler receives the command sent
  - 50 concurrent `send`s in a `TaskGroup` each get their own reply, and none sees `.unreachable`
- [x] write tests for failures:
  - `.unreachable`: no socket file, or a stale socket file
  - `.connectFailed`: a regular file at the path
  - `.timedOut`: a held handler, with a short `replyTimeout`
  - `.connectionClosed`: a raw listener that closes without replying
  - `.invalidReply`: a raw listener that replies with something that is not a response
  - `.pathTooLong`: a path that is too long
- [x] run tests - must pass before task 6

### Task 6: `ControlServer` startup over an existing path

**Files:**
- Modify: `Sources/EMinorCoreApple/ControlServer.swift`
- Create: `Tests/EMinorCoreAppleTests/ControlServerLifecycleTests.swift`

- [x] `start`: the parent directory gets `0700` when created; check an existing path with `ControlClient` (`startupCheckTimeout`) and map the outcomes as in the Technical Details table
- [x] `stop`: remove the file only while its device and inode are still this server's
- [x] write tests:
  - start creates the directory with `0700`, plus the socket
  - a stale socket is replaced
  - a second server on the same path fails with `anotherInstanceRunning` and leaves the first one working
  - a server whose handler answers `ping` with an error still counts as `anotherInstanceRunning`
  - after `stop`, a new server can start on the path
- [x] write tests for errors and edge cases:
  - a regular file at the path is left untouched, and start fails with `pathOccupied`
  - a raw listener that accepts but never answers gives `socketInUse`, with a short `startupCheckTimeout`
  - `stop` after the socket file was replaced by another socket leaves the new one in place
- [x] run tests - must pass before task 7

### Task 7: Refactors for UI commands: `NotesCommand` and `UserPath`

**Files:**
- Modify: `Sources/EMinorCLIKit/EMinorCommand.swift`
- Create: `Sources/EMinorCLIKit/NotesCommand.swift`
- Modify: `Sources/EMinorCLIKit/Commands/*.swift` (conform to `NotesCommand`)
- Modify: `Tests/EMinorCLIKitTests/GlobalOptionsTests.swift` (`ProbeCommand` conforms to `NotesCommand`)
- Create: `Sources/EMinorCLIKit/UserPath.swift`
- Modify: `Sources/EMinorCLIKit/NotesRoot.swift`
- Create: `Tests/EMinorCLIKitTests/UserPathTests.swift`
- Modify: `AGENTS.md` (Logging and output: leaf commands include `GlobalOptions` through `NotesCommand`, or `ControlOptions`)

- [x] commit 1:
  - `EMinorCommand` requires `isJSONOutput`
  - add `NotesCommand` with `global`, and an extension that provides `isJSONOutput`
  - every existing leaf command and `ProbeCommand` conform to `NotesCommand`
- [x] commit 2: extract `UserPath` from `NotesRoot.directory(at:givenBy:context:)`, parameterised by the directory hint and the message wording; `NotesRoot` calls it, and its messages stay the same
- [x] write `UserPathTests`: `~`, `~/x`, absolute, relative, empty, `~user/x`, and the file hint vs the directory hint
- [x] no behaviour change; the existing CLI tests are the check
- [x] run tests - must pass before task 8

### Task 8: Socket options, resolution and context members

**Files:**
- Create: `Sources/EMinorCLIKit/ControlOptions.swift`
- Create: `Sources/EMinorCLIKit/ControlSocket.swift`
- Create: `Sources/EMinorCLIKit/ControlTimeouts.swift`
- Modify: `Sources/EMinorCLIKit/CLIContext.swift`
- Modify: `Tests/EMinorCLIKitTests/CLITestHarness.swift`
- Create: `Tests/EMinorCLIKitTests/ControlSocketTests.swift`
- Modify: `Tests/EMinorCLIKitTests/CLIContextTests.swift`

- [x] add `ControlOptions`, and `ControlSocket.resolve` (the URL and whether it is the default) through `UserPath`
- [x] add the `CLIContext` members:
  - `launchApp`, async; macOS: `open` with its output discarded, resumed from `terminationHandler`
  - `pauseBeforeRetry`
  - `controlTimeouts`
- [x] extend `CLITestHarness`: a launch counter and launch hook, a no-op pause, short or default timeouts, and an option to run under `withShortTemporaryDirectory` (tests pass that directory as the harness root, so no extra option was needed)
- [x] write tests for `ControlSocket.resolve`:
  - `--socket` wins over `EMINOR_SOCKET`, which wins over the default
  - an empty `EMINOR_SOCKET` counts as unset
  - `~` and relative paths
  - `--socket ""` is rejected
  - the default flag is set only for the default path
- [x] write tests: `CLIContext.live()` has the 10 s and 1 s timeouts
- [x] run tests - must pass before task 9

### Task 9: `app_unreachable`, `app_error` and the error mapping

**Files:**
- Modify: `Sources/EMinorCLIKit/CLIError.swift`
- Modify: `Sources/EMinorCLIKit/CLI.swift` (doc comment: exit 3)
- Modify: `Tests/EMinorCLIKitTests/CLIErrorTests.swift`

- [x] add `app_unreachable` (exit 3) and `app_error` (exit 1)
- [x] add initialisers from a server `ControlError` and from `ControlClientError` (Darwin only) with the messages from the mapping table, plus separate ones for a failed launch, an unreachable overridden path and a failed start
- [x] write tests for every row of the mapping table, including the exit codes and that messages name no internal types
- [x] run tests - must pass before task 10

### Task 10: `AppConnection` and the server fixture

**Files:**
- Create: `Sources/EMinorCLIKit/AppConnection.swift`
- Create: `Tests/EMinorCLIKitTests/ControlServerFixture.swift`
- Create: `Tests/EMinorCLIKitTests/AppConnectionTests.swift`

- [x] implement `AppConnection.send` as in Technical Details:
  - launch only on the default path; `panel.hide` without launching
  - retry only while unreachable; never resend after another error
  - non-Apple platforms fail at once
- [x] add `ControlServerFixture` (macOS and iOS only): runs a `ControlServer` with a `RecordingControlHandler` on the harness's default socket path, and stops it afterwards
- [x] write tests:
  - a running server is not launched
  - a missing server on the default path leads to one launch, then success once the launch hook starts the server
  - `panel.hide` with no server returns `visible: false` and does not launch
- [x] write tests for failures:
  - a launch that never brings up the server gives `app_unreachable` after 30 pings
  - a failed launch gives `app_unreachable` at once
  - an overridden path never launches
  - a retry ping that times out (held handler, short ping timeout) stops the retries with the "started but did not answer" message
  - a request that times out (held handler, short reply timeout) is neither retried nor resent: the handler saw it once
- [x] run tests - must pass before task 11

### Task 11: `eminor panel show|hide|toggle`

**Files:**
- Create: `Sources/EMinorCLIKit/PanelCommand.swift`
- Create: `Sources/EMinorCLIKit/Commands/PanelShowCommand.swift`
- Create: `Sources/EMinorCLIKit/Commands/PanelHideCommand.swift`
- Create: `Sources/EMinorCLIKit/Commands/PanelToggleCommand.swift`
- Modify: `Sources/EMinorCLIKit/RootCommand.swift`
- Create: `Tests/EMinorCLIKitTests/PanelCommandTests.swift`

- [x] add the `panel` group and its three leaf commands on `ControlOptions`, sending `panel.show`, `panel.hide` and `panel.toggle`
- [x] write tests for each command:
  - the handler receives the right command
  - text output is empty, and `--json` prints `{"visible": …}`
  - `--socket` and `EMINOR_SOCKET` are honoured
- [x] write tests for errors:
  - `--dir` is a usage error
  - no app on an overridden socket gives exit 3 `app_unreachable` (text and JSON), without launching
  - a handler `internal` gives exit 1 `app_error`
  - `eminor panel` prints help
- [x] run tests - must pass before task 12

### Task 12: `eminor note open <ref>`

**Files:**
- Create: `Sources/EMinorCLIKit/Commands/NoteOpenCommand.swift`
- Modify: `Sources/EMinorCLIKit/NoteCommand.swift`
- Create: `Tests/EMinorCLIKitTests/NoteOpenCommandTests.swift`

- [x] add `note open <ref>` on `ControlOptions`, sending `note.open` with the ref unchanged (the app resolves it)
- [x] write tests: the handler receives the ref; text output is empty; `--json` prints `{"id", "path"}`, including `id: null`
- [x] write tests for errors: handler `not_found` and `ambiguous` exit 2 with the app's message; `--dir` is a usage error; a missing ref argument is a usage error
- [x] run tests - must pass before task 13

### Task 13: `eminor note new --open`

**Files:**
- Modify: `Sources/EMinorCLIKit/Commands/NoteNewCommand.swift`
- Modify: `Sources/EMinorCLIKit/CLIError.swift` (optional `note`)
- Modify: `Sources/EMinorCLIKit/Output.swift` (`note` in the JSON error object)
- Modify: `Tests/EMinorCLIKitTests/NoteNewCommandTests.swift`
- Modify: `Tests/EMinorCLIKitTests/OutputTests.swift`

- [x] add `--open` and `--socket`: create the note as today, then send `note.open` with the full `id`, and print the usual output once the open succeeds
- [x] on a failed open:
  - text: the `id` on stdout, then "created note <id> but could not open it: …" on stderr
  - JSON: the error object with `note`
  - the open error's code and exit code; the note stays on disk
- [x] write tests:
  - `--open` creates the note, and the handler receives its full `id`
  - text and JSON output equal those of `note new` without `--open`
  - `Output` writes `note` into the JSON error object
- [x] write tests for errors:
  - `--socket` without `--open` is a usage error
  - the app answering `not_found` (another notes folder) exits 2; text mode prints the `id` on stdout, the JSON error carries `note`, and the file stays on disk
  - an unreachable app exits 3, and the file stays on disk
- [x] run tests - must pass before task 14

### Task 14: Verify acceptance criteria

- [x] every command, error code, framing rule and lifecycle rule in `control-protocol.md` v1 has a test
- [x] every UI command row and the `app_unreachable`/`app_error` codes in `cli.md` have a test
- [x] check edge cases:
  - unknown fields ignored on both sides
  - a too-long socket path
  - a stale socket, and a non-socket file at the path
  - an idle client, a client that disconnects, and `stop` with a client attached or a handler running
- [x] run the full suite: `swift build`, `swift test`, `swift format lint --strict --recursive Sources Tests`
- [x] run `swift build -c release` (warnings are errors); check that every `@unchecked Sendable` or `nonisolated(unsafe)` has a comment saying why it is safe
- [x] by hand, with no app installed:
  - `swift run eminor panel show` exits 3 at once, because the launch fails, with the CLI's own message only (no output from `open`)
  - `swift run eminor panel hide --json` prints the pretty-printed `{"visible": false}` and exits 0

### Task 15: [Final] Update documentation

- [x] `docs/architecture.md`: "Built so far" includes the protocol types, `ControlServer`, `ControlClient` and the UI commands
- [x] `README.md`: UI commands in the CLI usage section, noting that they need the app
- [x] `docs/README.md`: control-protocol status if it changed (unchanged: still Draft v1)
- [x] `AGENTS.md` testing conventions:
  - `withShortTemporaryDirectory` and the socket-path-length rule
  - `RecordingControlHandler` in `EMinorTestSupport`
  - the timeout-test exception to "tests never sleep"
- [x] move this plan to `docs/plans/completed/` (done by the orchestrator after reviews)

## Post-Completion

*Items requiring manual intervention or external systems - no checkboxes, informational only*

**App slice:**
- implement `ControlHandling` in the app:
  - `ping` returns the bundle version
  - the panel commands hop to the `@MainActor`
  - `note.open` resolves through the app's `FolderStore` index. On an `id` miss, it refreshes from disk before answering `not_found`, so a note the CLI has just written is found before FSEvents reports it. It maps `StoreError` to the protocol's codes
- start `ControlServer` once the app can serve commands (so a launch-and-retry `note.open` does not time out on the first scan); quit on `anotherInstanceRunning`; show an error item in the menu on `socketInUse` or `pathOccupied`; call `stop()` on quit
- manual check: `echo '{"v":1,"cmd":"ping"}' | nc -U ~/Library/Application\ Support/EMinor/eminor.sock`
- manual check: with the app not running, `eminor panel toggle` launches it, and the panel appears within 3 s
- manual check: `eminor note new --title x --open` shows the new note
