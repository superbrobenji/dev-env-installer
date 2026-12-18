# OS-agnostic git + ssh config

## Intent

The dev-env-installer checks out the user's dotfiles repo
(`superbrobenji/dotfiles`) into `$HOME`. The checked-out `.ssh/config`
and git configs today carry macOS-only settings and hard-coded
`id_ed25519*` key names. On Linux boxes the user has to hand-tweak
after install.

Make install work on both macOS and Linux with no manual tweaks, while
keeping all existing macOS behaviour.

## Goals

- Mac install: produces exactly the same effective config as today.
- Linux install: `ssh` parses `~/.ssh/config` without error.
- Linux install: `git commit` with SSH signing picks the right key.
- Per-context (personal / work) key suffix is used when that key file
  exists; falls back to the unsuffixed base key when it does not.
- Dotfiles repo stays the single source of truth; installer only adds
  a per-machine override layer.

## Non-goals

- Generating SSH keys. Keys already exist or the user creates them.
- Supporting other OSes (Windows, BSD).
- Reworking the bare-repo `cp -a` checkout model in `dotfiles.sh`.
- Credential helper selection (not currently set anywhere; out of scope).

## Anti-goals

- Deleting or hiding `UseKeychain yes` on macOS (regression risk).
- Templating `.gitconfig` or `.ssh/config` through the installer at
  checkout time (couples installer to file contents; breaks
  `git -C $DOTFILES_DIR status` ergonomics).

## Constraints

- `.gitconfig` is replaced from the dotfiles repo on every install
  (`checkout_dotfiles` in `dotfiles.sh`). Any installer-written git
  config must live in a *separate* file that `.gitconfig` includes.
- `lib/detect.sh` exposes `$OS` (`macos` | `linux`). Reuse it.
- Git applies `[include]` inline; later-loaded values win. The override
  file must be included **after** the hard-coded defaults.
- `IncludeIf "gitdir:~/projects/personal/"` already pulls
  `~/.gitconfig-personal`; the personal-context override file must be
  included from that file, and same for work.

## Approaches considered

1. **`IgnoreUnknown` + OS-detected local override (chosen).**
   Dotfiles repo makes `.ssh/config` tolerant of `UseKeychain` on Linux
   and lists both ed25519 and ecdsa `IdentityFile` entries so ssh picks
   whichever is on disk. Installer writes `~/.gitconfig-local*` files
   with OS-specific `signingkey` + `sshCommand`.
2. Installer renders `.gitconfig` and `.ssh/config` from `.template`
   per OS. Rejected: breaks the bare-repo checkout model and couples
   the installer to file contents.
3. Key-presence detection instead of OS detection. Rejected: ambiguous
   when several keys coexist; need a tie-break anyway. We do use
   key-presence for the `_personal` / `_work` *suffix* within an
   OS-picked algorithm.

## How it gets built

### Dotfiles repo (`~/projects/personal/dotfiles`)

**`.ssh/config`** — one edit at the top of the file, one extra
`IdentityFile` line per Host:

```
IgnoreUnknown UseKeychain

Host github.com
  HostName github.com
  AddKeysToAgent yes
  IdentitiesOnly yes
  User git
  UseKeychain yes
  IdentityFile ~/.ssh/id_ed25519_personal
  IdentityFile ~/.ssh/id_ecdsa_personal
  IdentityFile ~/.ssh/id_ecdsa
```

Same shape for `Host github-personal` / `github-work`, with the
suffix matching the host.

Semantics:
- `IgnoreUnknown UseKeychain` — Linux `ssh` silently skips the mac-only
  directive. Mac keeps honouring it.
- Multiple `IdentityFile` lines — ssh tries each in order; non-existent
  files are skipped. Mac uses the ed25519 entry; Linux falls through to
  ecdsa.
- Plain `id_ecdsa` (no suffix) is the last-resort fallback for
  single-key machines.

**`.gitconfig`** — append at EOF:

```
[include]
    path = ~/.gitconfig-local
```

**`.gitconfig-personal.template`** — drop the hard-coded `signingkey`
and `sshCommand`, append:

```
[include]
    path = ~/.gitconfig-local-personal
```

**`.gitconfig-work.template`** — same pattern with
`~/.gitconfig-local-work`.

### Installer (`dev-env-installer/dotfiles.sh`)

Add `write_gitconfig_local()`:

- Reads `$OS` from `lib/detect.sh`.
- Picks algorithm: `macos` → `ed25519`, `linux` → `ecdsa`.
- Writes `~/.gitconfig-local`:
  ```
  [user]
      signingkey = ~/.ssh/id_<algo>
  ```
- For each context in `personal`, `work`:
  - Suffixed path = `~/.ssh/id_<algo>_<context>`.
  - Base path = `~/.ssh/id_<algo>`.
  - If suffixed file exists → use it; else use base path.
  - Write `~/.gitconfig-local-<context>`:
    ```
    [user]
        signingkey = <chosen path>
    [core]
        sshCommand = ssh -i <chosen path> -o IdentitiesOnly=yes
    ```

Call from `run_dotfiles()` after `setup_gitconfig_overrides`.

Overwrite on every install so a newly-added key is picked up.

## Left to the builder

- Exact bash style matches surrounding `dotfiles.sh` (shellcheck clean,
  `log`/`success` helpers, quoting).
- File perms on written local files: `0644` is fine (same as
  `.gitconfig`).
- Idempotency: always overwrite; no check-then-skip.

## Verification

- Dry-run on this Linux box: generated `~/.gitconfig-local*` has
  `id_ecdsa` paths.
- `git -c include.path=~/.gitconfig-local config --get user.signingkey`
  returns the ecdsa path.
- `ssh -G github.com` on Linux prints no `Bad configuration option`.
- On macOS the effective config is unchanged (same signingkey, same
  `UseKeychain yes` honoured).
