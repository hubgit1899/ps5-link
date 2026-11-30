# Contributing

Describe a reproducible problem in an issue before proposing a broad redesign. For code changes, use a branch and open a pull request with the resulting behavior, relevant tests, and any limitations of validation.

## Development

Build on Apple Silicon with macOS 12+, Apple Command Line Tools/Xcode and Python 3:

```bash
bash scripts/build.sh
```

The build runs the app self-tests, adapter-selection tests, plist regression tests, mocked worker recovery/rollback tests, and the stop-cleanup regression. Tests must not modify the developer’s live networking or install privileged services.

Keep changes small, native and dependency-light. Reuse the shared adapter-selection policy. Preserve finite privileged requests, peer code validation, ownership-aware cleanup, and native menu tracking. Never add password storage, broad sudo permissions, automatic quarantine removal, or global firewall resets.

For UI changes, manually check the normal window, minimized-window restore, and status-menu opening/dismissal over another app’s full-screen window. For networking changes, distinguish fixture results from real adapter/PS5 tests.

## Public data

Do not commit local diagnostics, user preferences, Wi-Fi credentials, certificates/private keys, personal screenshots, serial numbers, chat history, or build outputs. Generated apps and release archives belong in Releases, not the source tree.

Contributions are made under the repository’s MIT license.
