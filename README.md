# term

Portable macOS terminal setup matching the current iTerm2 environment.

It installs:

- iTerm2 and JetBrains Mono Nerd Font;
- Oh My Zsh at the tested revision;
- Starship prompt;
- minimal `fzf-tab` completion panel;
- `fzf`, `zoxide`, `eza`, `bat`, `fd`, and Git Delta;
- autosuggestions, syntax highlighting, and extra Zsh completions;
- the current iTerm2 colors, background image, font, blur, transparency,
  100,000-line scrollback, and silent bell behavior.

## Install

After cloning or copying this repository to a new Mac:

```bash
./install.sh
```

Once the repository has a remote, the whole bootstrap can be a single command:

```bash
git clone <repository-url> ~/dev/pet/term && ~/dev/pet/term/install.sh
```

The installer is safe to run again. Existing configuration files are copied to
`~/.term-backups/<timestamp>` before they are replaced.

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
