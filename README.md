# term

Portable macOS terminal setup matching the current iTerm2 environment.

[![Validate installer](https://github.com/malinatrash/term/actions/workflows/validate.yml/badge.svg)](https://github.com/malinatrash/term/actions/workflows/validate.yml)

It installs:

- iTerm2 and JetBrains Mono Nerd Font;
- Oh My Zsh at the tested revision;
- Starship prompt;
- minimal `fzf-tab` completion panel;
- `fzf`, `zoxide`, `eza`, `bat`, `fd`, and Git Delta;
- autosuggestions, syntax highlighting, and extra Zsh completions;
- the current iTerm2 colors, background image, font, blur, transparency,
  100,000-line scrollback, and silent bell behavior.

## One-command install

Paste this into Terminal on a new Mac:

```bash
curl -fsSL https://raw.githubusercontent.com/malinatrash/term/main/bootstrap.sh | bash
```

The bootstrap downloads the public repository to a temporary directory, runs
the installer, and removes the temporary files when it finishes.

If you prefer to inspect the source before running it:

```bash
git clone https://github.com/malinatrash/term.git ~/dev/pet/term
cd ~/dev/pet/term
./install.sh
```

The installer is safe to run again. Existing configuration files are copied to
`~/.term-backups/<timestamp>` before they are replaced.

The installer displays every stage explicitly and uses a colored spinner for
long-running steps. If a step fails, its captured output is printed immediately.

Restart iTerm2 after installation. A new shell can be loaded without restarting:

```bash
exec zsh
```

## Verify

```bash
./install.sh --check
```

## Completion keys

- `Tab`: open the compact completion panel or move down.
- `Shift+Tab`: move up.
- `Enter`: accept.
- `Esc` or `Ctrl+C`: close.
- `Ctrl+R`: fuzzy history search.
- `Ctrl+T`: fuzzy file search.

## Scope

The project contains no passwords, tokens, Git credentials, SSH keys, or shell
history. Homebrew installs current compatible formula releases; `versions.lock`
records the versions used when this snapshot was created.
