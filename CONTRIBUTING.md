# Contributing

E Minor is a personal project developed in the open. Issues are welcome; pull requests are not accepted, so please do not open one. Each change follows a spec-first process (spec, plan, implementation, tests) that is hard to share, so ideas are best raised as an issue, where they can be discussed and, if they fit, implemented.

## Reporting a bug

Open an issue with:

- what you did, what you expected and what happened instead
- your macOS version and Mac model (Apple silicon is required)
- the output of `eminor --version`
- for problems with notes on disk, the output of `eminor doctor`, and whether the notes folder is in iCloud Drive, on a network volume or local

Do not paste the content of your notes; a minimal note that reproduces the problem is enough.

## Suggesting a feature

Open an issue that describes the problem you want solved, not only the solution. The goals and non-goals in [`docs/vision.md`](docs/vision.md) explain what E Minor is meant to be.

## Security

Do not report vulnerabilities in public issues; see [SECURITY.md](SECURITY.md).

## Design documents

How E Minor works is specified in [`docs/`](docs/README.md): the file format, the CLI, the control protocol, the app and sync. [`docs/decisions.md`](docs/decisions.md) records why things are the way they are, including the decision to accept issues but not pull requests (D63).
