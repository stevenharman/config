#!/usr/bin/env bash
# Tests bin/enable_sudo_touchid against a scratch PAM_DIR.
set -uo pipefail

script="$(cd "$(dirname "$0")/.." && pwd)/bin/enable_sudo_touchid"
failures=0

fail() { echo "  ✗ $1"; failures=$((failures + 1)); }

new_pam_dir() {
  local dir
  dir="$(mktemp -d)"
  printf 'auth       sufficient     pam_smartcard.so\nauth       required       pam_opendirectory.so\n' > "$dir/sudo"
  printf '# sudo_local: local config file which survives system update and is included for sudo\n# uncomment following line to enable Touch ID for sudo\n#auth       sufficient     pam_tid.so\n' > "$dir/sudo_local.template"
  echo "$dir"
}

tid_lines() { grep -hcE '^[[:space:]]*auth[[:space:]].*pam_tid\.so' "$@" 2>/dev/null | paste -sd+ - | bc; }

# Uncomments the template's line into sudo_local.
dir="$(new_pam_dir)"
PAM_DIR="$dir" "$script" > /dev/null
grep -qE '^auth[[:space:]]+sufficient[[:space:]]+pam_tid\.so' "$dir/sudo_local" || fail "sudo_local lacks an uncommented pam_tid.so line"
grep -q 'pam_tid' "$dir/sudo" && fail "edited $dir/sudo"

# Already enabled in sudo: change nothing.
dir="$(new_pam_dir)"
printf 'auth       sufficient     pam_tid.so\n' | cat - "$dir/sudo" > "$dir/sudo.new" && mv "$dir/sudo.new" "$dir/sudo"
out="$(PAM_DIR="$dir" "$script")"
[[ -e "$dir/sudo_local" ]] && fail "created sudo_local when sudo already had pam_tid.so"
[[ "$out" == *"already enabled"* ]] || fail "didn't report already enabled (got: $out)"

# Running twice leaves exactly one line.
dir="$(new_pam_dir)"
PAM_DIR="$dir" "$script" > /dev/null
PAM_DIR="$dir" "$script" > /dev/null
[[ "$(tid_lines "$dir/sudo" "$dir/sudo_local")" == 1 ]] || fail "expected exactly one pam_tid.so line after two runs"

# No template: sudo_local is created with the line.
dir="$(new_pam_dir)"
rm "$dir/sudo_local.template"
PAM_DIR="$dir" "$script" > /dev/null
[[ "$(tid_lines "$dir/sudo_local")" == 1 ]] || fail "no template: expected sudo_local with one pam_tid.so line"

# No stray backup files.
dir="$(new_pam_dir)"
PAM_DIR="$dir" "$script" > /dev/null
extra="$(find "$dir" -mindepth 1 ! -name sudo ! -name sudo_local ! -name sudo_local.template)"
[[ -z "$extra" ]] || fail "left stray files: $extra"

exit "$failures"
