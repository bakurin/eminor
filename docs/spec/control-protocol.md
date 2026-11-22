# Control protocol — v1

Status: **Draft**. How a client (the `eminor` CLI or any other program) controls a running E Minor app. The Codable types live in `EMinorCore` so other Swift frontends can implement the same server.

## Transport

- Unix domain stream socket
- Default path: `~/Library/Application Support/EMinor/eminor.sock`. The directory is created with mode `0700`, the socket with `0600`
- The server rejects connections from other users by checking the peer's UID (`getpeereid`)

## Framing

1. The client connects and sends one JSON object followed by `\n`
2. The server replies with one JSON object followed by `\n`
3. The server closes the connection

Requests larger than 1 MiB are rejected with `bad_request`. A client that sends nothing for 5 seconds is disconnected.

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

## Commands

| `cmd` | `args` | `result` |
|---|---|---|
| `ping` | — | `{"app": "1.0.0", "protocol": 1}` |
| `panel.show` | — | `{"visible": true}` |
| `panel.hide` | — | `{"visible": false}` |
| `panel.toggle` | — | `{"visible": bool}` |
| `note.open` | `{"ref": string}` | `{"id": string \| null, "path": string}` |

`note.open` resolves `ref` with the same rules as the CLI (see [cli.md](cli.md#note-refs)) and shows the panel with that note.

## Error codes

| Code | Meaning |
|---|---|
| `bad_request` | Not valid JSON, missing fields, or too large |
| `unsupported_version` | `v` is higher than the server supports |
| `unknown_command` | `cmd` not recognised |
| `invalid_argument` | `args` missing or of the wrong type |
| `not_found` | Ref matches no note |
| `ambiguous` | Ref matches several notes |
| `internal` | Unexpected server failure |

## Compatibility rules

- Adding commands, optional `args` fields, or `result` fields does **not** change `v`
- Clients and servers ignore fields they do not know
- Removing or changing the meaning of a field requires `v: 2`; a v2 server keeps answering v1 requests

## Server lifecycle

- At startup the app tries to connect to the socket path:
  - a `ping` answer means another instance is running: the new instance quits
  - a connection failure on an existing file means a stale socket left after a crash: it is removed and recreated
- The socket file is removed on normal quit

## Open questions

1. Should `note.new` exist in the protocol, or is `eminor note new --open` (create via the core, then `note.open`) enough?
2. Event feed for automation (`events.read` or a streaming subscription, as in agterm): needed in v1?
