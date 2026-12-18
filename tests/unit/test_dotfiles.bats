#!/usr/bin/env bats

load helpers

setup() {
  load_lib core.sh
  source "${PROJECT_ROOT}/dotfiles.sh"
}

@test "default_branch resolves origin/HEAD" {
  local tmp
  tmp="$(mktemp -d)"
  ( cd "$tmp" && git init -q --bare remote.git )
  ( cd "$tmp" && git clone -q remote.git work )
  ( cd "$tmp/work" \
    && git config user.email t@t \
    && git config user.name t \
    && git commit --allow-empty -qm init \
    && git push -q origin master 2>/dev/null || git push -q origin main 2>/dev/null )
  ( cd "$tmp/work" && git remote set-head origin -a >/dev/null )
  run default_branch "$tmp/work"
  assert_success
  [[ "$output" =~ ^(main|master)$ ]]
  rm -rf "$tmp"
}

@test "_is_local_override returns 0 for .gitconfig-work" {
  run _is_local_override ".gitconfig-work"
  assert_success
}

@test "_is_local_override returns 0 for .gitconfig-personal" {
  run _is_local_override ".gitconfig-personal"
  assert_success
}

@test "_is_local_override returns 0 for .ssh/id_rsa" {
  run _is_local_override ".ssh/id_rsa"
  assert_success
}

@test "_is_local_override returns 0 for .ssh/id_ed25519" {
  run _is_local_override ".ssh/id_ed25519"
  assert_success
}

@test "_is_local_override returns 0 for .ssh/known_hosts" {
  run _is_local_override ".ssh/known_hosts"
  assert_success
}

@test "_is_local_override returns 1 for .zshrc" {
  run _is_local_override ".zshrc"
  assert_failure
}

@test "setup_ssh_dir creates ~/.ssh with perms 700" {
  HOME="$(mktemp -d)"
  setup_ssh_dir
  [ -d "$HOME/.ssh" ]
  local perms
  perms="$(stat -f "%Lp" "$HOME/.ssh" 2>/dev/null || stat -c "%a" "$HOME/.ssh")"
  [ "$perms" = "700" ]
  rm -rf "$HOME"
}

@test "setup_ssh_dir is idempotent when dir exists" {
  HOME="$(mktemp -d)"
  mkdir -p "$HOME/.ssh"
  chmod 755 "$HOME/.ssh"
  setup_ssh_dir
  local perms
  perms="$(stat -f "%Lp" "$HOME/.ssh" 2>/dev/null || stat -c "%a" "$HOME/.ssh")"
  [ "$perms" = "700" ]
  rm -rf "$HOME"
}

@test "fix_ssh_permissions sets 600 on ~/.ssh/config if present" {
  HOME="$(mktemp -d)"
  mkdir -p "$HOME/.ssh"
  touch "$HOME/.ssh/config"
  chmod 644 "$HOME/.ssh/config"
  fix_ssh_permissions
  local perms
  perms="$(stat -f "%Lp" "$HOME/.ssh/config" 2>/dev/null || stat -c "%a" "$HOME/.ssh/config")"
  [ "$perms" = "600" ]
  rm -rf "$HOME"
}

@test "fix_ssh_permissions is no-op when config absent" {
  HOME="$(mktemp -d)"
  mkdir -p "$HOME/.ssh"
  run fix_ssh_permissions
  assert_success
  rm -rf "$HOME"
}

@test "setup_gitconfig_overrides writes both config files from templates" {
  HOME="$(mktemp -d)"
  DOTFILES_DIR="$(mktemp -d)"
  printf '[user]\n\temail = [PERSONAL EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-personal.template"
  printf '[user]\n\temail = [WORK EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-work.template"
  YES=1 setup_gitconfig_overrides
  [ -f "$HOME/.gitconfig-personal" ]
  [ -f "$HOME/.gitconfig-work" ]
  rm -rf "$HOME" "$DOTFILES_DIR"
}

@test "setup_gitconfig_overrides leaves placeholders when YES=1" {
  HOME="$(mktemp -d)"
  DOTFILES_DIR="$(mktemp -d)"
  printf '[user]\n\temail = [PERSONAL EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-personal.template"
  printf '[user]\n\temail = [WORK EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-work.template"
  YES=1 setup_gitconfig_overrides
  run grep '\[PERSONAL EMAIL\]' "$HOME/.gitconfig-personal"
  assert_success
  run grep '\[WORK EMAIL\]' "$HOME/.gitconfig-work"
  assert_success
  rm -rf "$HOME" "$DOTFILES_DIR"
}

@test "setup_gitconfig_overrides substitutes emails interactively" {
  HOME="$(mktemp -d)"
  DOTFILES_DIR="$(mktemp -d)"
  printf '[user]\n\temail = [PERSONAL EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-personal.template"
  printf '[user]\n\temail = [WORK EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-work.template"
  printf 'personal@example.com\nwork@corp.com\n' | setup_gitconfig_overrides
  run grep 'personal@example.com' "$HOME/.gitconfig-personal"
  assert_success
  run grep 'work@corp.com' "$HOME/.gitconfig-work"
  assert_success
  rm -rf "$HOME" "$DOTFILES_DIR"
}

@test "setup_gitconfig_overrides is idempotent when files exist" {
  HOME="$(mktemp -d)"
  DOTFILES_DIR="$(mktemp -d)"
  printf '[user]\n\temail = [PERSONAL EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-personal.template"
  printf '[user]\n\temail = [WORK EMAIL]\n' > "$DOTFILES_DIR/.gitconfig-work.template"
  echo "existing personal" > "$HOME/.gitconfig-personal"
  echo "existing work" > "$HOME/.gitconfig-work"
  YES=1 setup_gitconfig_overrides
  run cat "$HOME/.gitconfig-personal"
  assert_output "existing personal"
  run cat "$HOME/.gitconfig-work"
  assert_output "existing work"
  rm -rf "$HOME" "$DOTFILES_DIR"
}

@test "ensure_zshrc_local_stub creates .zshrc.local if missing" {
  HOME="$(mktemp -d)"
  ensure_zshrc_local_stub
  [ -f "$HOME/.zshrc.local" ]
  rm -rf "$HOME"
}

@test "ensure_zshrc_local_stub does not overwrite existing .zshrc.local" {
  HOME="$(mktemp -d)"
  echo "existing" > "$HOME/.zshrc.local"
  ensure_zshrc_local_stub
  run cat "$HOME/.zshrc.local"
  assert_output "existing"
  rm -rf "$HOME"
}

@test "write_gitconfig_local on macos writes id_ed25519 signingkey" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=macos write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ed25519" "$tmp/.gitconfig-local"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local on linux writes id_ecdsa signingkey" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ecdsa" "$tmp/.gitconfig-local"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local uses _personal suffix when that key file exists" {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.ssh"
  touch "$tmp/.ssh/id_ecdsa_personal"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ecdsa_personal" "$tmp/.gitconfig-local-personal"
  assert_success
  run grep -F "sshCommand = ssh -i ~/.ssh/id_ecdsa_personal -o IdentitiesOnly=yes" "$tmp/.gitconfig-local-personal"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local falls back to base key when _personal is absent" {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.ssh"
  touch "$tmp/.ssh/id_ecdsa"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ecdsa" "$tmp/.gitconfig-local-personal"
  assert_success
  run grep -F "sshCommand = ssh -i ~/.ssh/id_ecdsa -o IdentitiesOnly=yes" "$tmp/.gitconfig-local-personal"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local falls back to base key when _work is absent" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ecdsa" "$tmp/.gitconfig-local-work"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local uses _work suffix when that key file exists" {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.ssh"
  touch "$tmp/.ssh/id_ed25519_work"
  HOME="$tmp" OS=macos write_gitconfig_local
  run grep -F "signingkey = ~/.ssh/id_ed25519_work" "$tmp/.gitconfig-local-work"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local overwrites existing files" {
  local tmp
  tmp="$(mktemp -d)"
  printf 'STALE\n' > "$tmp/.gitconfig-local"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "STALE" "$tmp/.gitconfig-local"
  assert_failure
  rm -rf "$tmp"
}

@test "write_gitconfig_local writes a do-not-edit header" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=linux write_gitconfig_local
  run grep -F "Generated by dev-env-installer" "$tmp/.gitconfig-local"
  assert_success
  rm -rf "$tmp"
}

@test "write_gitconfig_local fails on unsupported OS" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=freebsd run write_gitconfig_local
  assert_failure
  rm -rf "$tmp"
}

@test "write_gitconfig_local warns when signing key file is missing" {
  local tmp
  tmp="$(mktemp -d)"
  HOME="$tmp" OS=linux run write_gitconfig_local
  assert_success
  [[ "$output" == *"id_ecdsa"* ]]
  [[ "$output" == *"missing"* || "$output" == *"not found"* ]]
  rm -rf "$tmp"
}

@test "write_gitconfig_local warns about work fallback when only _personal key exists" {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.ssh"
  touch "$tmp/.ssh/id_ecdsa_personal"
  HOME="$tmp" OS=linux run write_gitconfig_local
  assert_success
  [[ "$output" == *"missing"* || "$output" == *"not found"* ]]
  [[ "$output" == *"id_ecdsa"* ]]
  [[ "$output" != *"id_ecdsa_personal"* ]]
  rm -rf "$tmp"
}

@test "write_gitconfig_local appends include to existing ~/.gitconfig-personal when missing" {
  local tmp
  tmp="$(mktemp -d)"
  cat > "$tmp/.gitconfig-personal" <<'EOF'
[user]
	email = old@example.com
	signingkey = ~/.ssh/id_ed25519_personal
[core]
	sshCommand = ssh -i ~/.ssh/id_ed25519_personal -o IdentitiesOnly=yes
EOF
  HOME="$tmp" OS=linux write_gitconfig_local
  grep -q "path = ~/.gitconfig-local-personal" "$tmp/.gitconfig-personal"
  grep -q "path = ~/.gitconfig-local-work" "$tmp/.gitconfig-work" 2>/dev/null \
    || [[ ! -e "$tmp/.gitconfig-work" ]]
  rm -rf "$tmp"
}

@test "write_gitconfig_local does not duplicate include line on re-run" {
  local tmp count
  tmp="$(mktemp -d)"
  printf '[user]\n\temail = old@example.com\n' > "$tmp/.gitconfig-personal"
  HOME="$tmp" OS=linux write_gitconfig_local
  HOME="$tmp" OS=linux write_gitconfig_local
  count=$(grep -c "path = ~/.gitconfig-local-personal" "$tmp/.gitconfig-personal")
  [[ "$count" -eq 1 ]]
  rm -rf "$tmp"
}

@test "effective git resolution picks per-context signingkey over global override" {
  local tmp
  tmp="$(mktemp -d)"
  mkdir -p "$tmp/.ssh" "$tmp/projects/personal/foo"
  touch "$tmp/.ssh/id_ed25519_personal" "$tmp/.ssh/id_ed25519_work"
  cat > "$tmp/.gitconfig" <<EOF
[user]
	name = Test User
[include]
	path = $tmp/.gitconfig-local
[includeIf "gitdir:$tmp/projects/personal/"]
	path = $tmp/.gitconfig-personal
[includeIf "gitdir:$tmp/projects/work/"]
	path = $tmp/.gitconfig-work
EOF
  cat > "$tmp/.gitconfig-personal" <<EOF
[user]
	email = p@example.com
[include]
	path = $tmp/.gitconfig-local-personal
EOF
  HOME="$tmp" OS=macos write_gitconfig_local
  sed -i "s|~/.gitconfig-local-personal|$tmp/.gitconfig-local-personal|g" "$tmp/.gitconfig-personal"
  ( cd "$tmp/projects/personal/foo" && git init -q )
  run env HOME="$tmp" git -C "$tmp/projects/personal/foo" config --get user.signingkey
  assert_success
  assert_output "~/.ssh/id_ed25519_personal"
  rm -rf "$tmp"
}
