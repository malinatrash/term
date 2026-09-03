# Contributing

Changes should stay within the scope of the macOS terminal setup.

## Before opening a pull request

1. Keep Iris as an external dependency from the official
   [versenilvis/homebrew-iris](https://github.com/versenilvis/homebrew-iris)
   Homebrew tap.
2. Do not add Iris source code, locally built Iris binaries, release workflows,
   secrets, machine-specific paths, or private service URLs.
3. Preserve existing user shell content and keep installation idempotent.
4. Run:

   ```bash
   sh tests/run.sh
   ```

5. Describe any macOS version and architecture used for a real installation
   test. Static CI is not a substitute for an end-to-end run in a disposable
   macOS account or VM.

Keep pull requests focused and update the README when installation behavior or
managed paths change.
