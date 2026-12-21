# Control protocol — v1

Status: **Draft**. How a client (the `eminor` CLI or any other program) controls a running E Minor app. The Codable types live in `EMinorCore` so other Swift frontends can implement the same server.

## Transport

- Unix domain stream socket
- Default path: `~/Library/Application Support/EMinor/eminor.sock`. The directory is created with mode `0700`, the socket with `0600`
- The server accepts connections only from its own user, checked by the peer's UID (`getpeereid`), and drops all others without a reply

## Framing

1. The client connects and sends one JSON object followed by `\n`. The request also ends when the client shuts down its writing side; bytes after the `\n` are ignored
2. The server replies with one JSON object followed by `\n`
3. The server closes the connection

A client stays connected until it has read the reply: a server that finds the peer already gone when it accepts the connection drops it without reading the request, so a fire-and-forget client loses its command.

- A request larger than 1 MiB, not counting the `\n`, is rejected with `bad_request`. A client that keeps sending after that may see the connection reset instead of the reply
- A client that sends nothing for 5 seconds is disconnected without a reply. This is an inactivity timeout: it restarts on every read and stops once the request is complete, so a slow command still gets its reply
- Clients wait up to 10 seconds for a reply, and 1 second for a `ping` at startup or while waiting for the app to launch. A client never resends a request that timed out, because `panel.toggle` is not idempotent

Debugging by hand:

```
echo '{"v":1,"cmd":"ping"}' | nc -U ~/Library/Application\ Support/EMinor/eminor.sock
```

## Messages

**Request**

```json
{"v": 1, "cmd": "note.open", "args": {"ref": "2c1d4a77"}}
```

| Field | Type | Required |
|---|---|---|
| `v` | integer, protocol version | yes |
| `cmd` | string | yes |
| `args` | object | no, defaults to `{}` |

**Success**

```json
{"ok": true, "result": {"id": "0193a2b4-7c1e-7d3a-9f00-3b5e2c1d4a77", "path": "work/meeting-notes.md"}}
```

**Error**

```json
{"ok": false, "error": {"code": "not_found", "message": "no note matches 2c1d4a77"}}
```

## Request validation

The server checks a request in this order and replies with the first failure:

1. Not UTF-8, not a JSON object, or `v` or `cmd` missing or of the wrong type: `bad_request`
2. `v` higher than the server supports: `unsupported_version`; `v` below 1: `bad_request`
3. `cmd` not known: `unknown_command`
4. `args` present but not an object, a required argument missing or of the wrong type (`note.open` without a non-empty string `ref`), or an optional argument with an invalid value (`note.open` with a `mode` other than `"visual"`, `"markdown"`, `"preview"` or `"edit"`): `invalid_argument`

Unknown fields in the request and in `args` are ignored.

## Commands

| `cmd` | `args` | `result` |
|---|---|---|
| `ping` | — | `{"app": "1.0.0", "protocol": 1}` |
| `panel.show` | — | `{"visible": true}` |
| `panel.hide` | — | `{"visible": false}` |
| `panel.toggle` | — | `{"visible": bool}` |
| `note.open` | `{"ref": string, "mode"?: "visual" \| "markdown" \| "preview" \| "edit"}` | `{"id": string \| null, "path": string}` |

`panel.toggle` goes by visibility: a visible panel is hidden, a hidden one is shown. The hotkey's focus rule (visible but not focused → focus) does not apply to it.

`note.open` resolves `ref` with the same rules as the CLI (see [cli.md](cli.md#note-refs)) and shows the panel with that note. It sees every note written before the request was sent. A note that is not downloaded is shown as a "Downloading…" placeholder and the command succeeds without waiting for the download; `id` is `null` when the note's `id` is not known (see [sync-and-conflicts.md](sync-and-conflicts.md#files-not-yet-downloaded)). A note larger than 1 MiB (the editor limit, D36) still succeeds; the panel shows a message instead of the editor. Errors: no notes folder, an unknown ref or a note that is gone give `not_found`; an ambiguous ref gives `ambiguous`; an invalid path gives `invalid_argument`; a refused leave (the open note could not be saved) or any other read failure gives `internal`. There is no `note.new`: `eminor note new --open` creates the note itself, then sends `note.open` with its full `id` and `"mode": "edit"`.

`mode` chooses whether the note is shown in Visual or Markdown (`"preview"` and `"edit"` are the older names of the same two modes, and the CLI sends them so that an app started before an update understands it), also when it is the note already shown. Without it the app's rules apply: the `openNotesIn` setting for a note with text, Edit for an empty one, and the note already shown keeps its mode (see [app.md](app.md#visual-and-markdown-modes)). An app that predates `mode` ignores it.

## Error codes

| Code | Meaning |
|---|---|
| `bad_request` | Not valid JSON, missing fields, or too large |
| `unsupported_version` | `v` is higher than the server supports |
| `unknown_command` | `cmd` not recognised |
| `invalid_argument` | `args` not an object, or a required argument missing or of the wrong type |
| `not_found` | Ref matches no note |
| `ambiguous` | Ref matches several notes |
| `internal` | Unexpected server failure |

## Compatibility rules

- Adding commands, optional `args` fields, or `result` fields does **not** change `v`
- Clients and servers ignore fields they do not know
- Removing or changing the meaning of a field requires `v: 2`; a v2 server keeps answering v1 requests

## Server lifecycle

- At startup the app tries to connect to the socket path:
  - a file that is not a socket makes startup fail; it is never removed
  - any answer to a `ping`, success or error, means another instance is running: the new instance quits
  - a socket that accepts the connection but does not answer the `ping` within 1 second counts as in use
  - a connection refused on an existing socket means a stale socket left after a crash: it is removed and recreated
- The socket file is removed on normal quit, and only when it is still the socket this server created
- Two instances starting at the same moment could each remove the other's socket. LaunchServices prevents that for the app

There is no event feed in v1; it stays under "Later" in [vision.md](vision.md).
