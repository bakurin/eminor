# Security policy

## Reporting a vulnerability

Report vulnerabilities privately through GitHub: on the repository's **Security** tab, choose **Report a vulnerability**. Do not open a public issue.

Include the E Minor version (`eminor --version`), the macOS version, the steps to reproduce and the impact you expect. You will get an answer as soon as possible; this is a personal project, so there is no guaranteed response time.

## Supported versions

Only the latest release gets fixes.

## Scope

E Minor makes no network requests. Areas where a vulnerability is most likely:

- the control socket in `~/Library/Application Support/EMinor/` that the CLI uses to drive the app
- reading and writing note files, including paths, symbolic links and files changed by other apps
- installing the command-line tool and the agent skill, which write into your home directory

Releases are signed ad hoc and not notarized. That macOS asks you to confirm the first launch is expected and not a vulnerability.
