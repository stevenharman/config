#!/usr/bin/env bash
# Tests bootstrap.sh's pure helpers, and lints it for prompts that would
# read the script itself under `curl | bash`.
# shellcheck disable=SC2016 # The grep patterns below match a literal $BOOTSTRAP_TTY.
set -uo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
failures=0

fail() { echo "  ✗ $1"; failures=$((failures + 1)); }

expect() {
  local description="$1" expected="$2" actual="$3"
  [[ "$actual" == "$expected" ]] || fail "$description: expected '$expected', got '$actual'"
}

# shellcheck source=bootstrap.sh
BOOTSTRAP_SOURCE_ONLY=1 source "$root/bootstrap.sh" || { echo "  ✗ couldn't source bootstrap.sh"; exit 1; }
set +e # bootstrap.sh turns on errexit; these tests check exit codes themselves.
BOOTSTRAP_TTY=/dev/null # There's no terminal under test; prompts read nothing.

expect "dns_safe_name plain" "boulevardier" "$(dns_safe_name "Boulevardier")"
expect "dns_safe_name apostrophe and spaces" "stevens-macbook-pro" "$(dns_safe_name "Steven's MacBook Pro")"
expect "dns_safe_name curly apostrophe, double space" "stevens-mac" "$(dns_safe_name "Steven’s  Mac")"
expect "dns_safe_name trims hyphens" "mac" "$(dns_safe_name " -Mac- ")"
expect "dns_safe_name transliterates accents" "joses-mac" "$(dns_safe_name "José's Mac")"
expect "dns_safe_name transliterates a leading accent" "ebene" "$(dns_safe_name "ébène")"
expect "dns_safe_name never returns empty" "mac" "$(dns_safe_name "日本")"
expect "dns_safe_name caps at 63 characters" 63 "$(dns_safe_name "$(printf 'a%.0s' {1..80})" | tr -d '\n' | wc -c | tr -d ' ')"

# Fakes for commands bootstrap.sh calls; each records its arguments.
calls=""
record() { calls="${calls}$*;"; }

gh() {
  record gh "$@"
  if [[ "$1 $2" == "auth status" ]]; then
    printf '%s\n' "$GH_STATUS"
    return "${GH_STATUS_RC:-0}"
  fi
}

GH_STATUS="  ✓ Logged in to github.com account stevenharman (keyring)
  - Token scopes: 'admin:public_key', 'gist', 'read:org', 'repo'
  X Failed to log in to github.com account someone-else (keyring)"
GH_STATUS_RC=1
calls=""
ensure_gh_auth > /dev/null
[[ "$calls" != *"auth login"* && "$calls" != *"auth refresh"* ]] || fail "ensure_gh_auth re-authenticated a logged-in account with the scope (calls: $calls)"

GH_STATUS="  X Failed to log in to github.com account stevenharman (keyring)"
calls=""
ensure_gh_auth > /dev/null
[[ "$calls" == *"auth login"* ]] || fail "ensure_gh_auth didn't log in after a failed login (calls: $calls)"

GH_STATUS="  ✓ Logged in to github.com account stevenharman (keyring)
  - Token scopes: 'gist', 'read:org', 'repo'"
GH_STATUS_RC=0
calls=""
ensure_gh_auth > /dev/null
[[ "$calls" == *"auth refresh"* && "$calls" != *"auth login"* ]] || fail "ensure_gh_auth didn't add the missing scope (calls: $calls)"

brew() { record brew "$@"; return 1; }
bundle_apps > /dev/null 2>&1 || fail "bundle_apps stopped bootstrap when brew bundle failed"
unset -f brew

# Firefox: offer the 1Password add-on only when no profile has it.
open() { record open "$@"; }
fake_home="$(mktemp -d)"
profiles="${fake_home}/Library/Application Support/Firefox/Profiles"

calls=""
HOME="$fake_home" offer_browser_extensions > /dev/null
[[ "$calls" == *"open -a Firefox https://addons.mozilla.org/firefox/addon/1password-x-password-manager/"* ]] ||
  fail "didn't open the Firefox add-on page when Firefox lacks 1Password (calls: $calls)"

mkdir -p "${profiles}/abc.default-release"
printf '{"addons":[{"id":"{d634138d-c276-4fc8-924b-40a0ea21d284}"}]}' > "${profiles}/abc.default-release/extensions.json"
calls=""
HOME="$fake_home" offer_browser_extensions > /dev/null
[[ "$calls" != *"open"* ]] || fail "opened the add-on page though Firefox already has 1Password (calls: $calls)"
unset -f open
rm -rf "$fake_home"

grep -A12 '^wait_for_1password()' "$root/bootstrap.sh" | grep -q 'App Store' ||
  fail "the 1Password pause doesn't ask to sign in to the App Store"

grep -A3 '^run_setup()' "$root/bootstrap.sh" | grep -q '.local/bin' || fail "run_setup doesn't put ~/.local/bin (native Claude Code) on PATH"

expect "display_name capitalizes" "Boulevardier" "$(display_name "boulevardier")"
expect "display_name keeps the rest" "MacBook air" "$(display_name "macBook air")"
same_key "ssh-ed25519 AAAAkey me@host.local" "ssh-ed25519 AAAAkey" || fail "same_key should ignore the comment"
same_key "ssh-ed25519 AAAAkey" "ssh-ed25519 AAAAother" && fail "same_key matched different keys"
same_key "" "ssh-ed25519 AAAAkey" && fail "same_key matched an empty key"
expect "key_title" "GitHub [Boulevardier]" "$(key_title "boulevardier")"

stray_reads="$(grep -nE '(^|[^_[:alnum:]])read ' "$root/bootstrap.sh" | grep -v '<"$BOOTSTRAP_TTY"')"
[[ -z "$stray_reads" ]] || fail "read without <\"\$BOOTSTRAP_TTY\": $stray_reads"

grep -E 'rake.* install' "$root/bootstrap.sh" | grep -q '<"$BOOTSTRAP_TTY"' || fail "rake install doesn't take input from \$BOOTSTRAP_TTY"
grep -q '^BOOTSTRAP_TTY="${BOOTSTRAP_TTY:-/dev/tty}"' "$root/bootstrap.sh" || fail "BOOTSTRAP_TTY doesn't default to /dev/tty"

exit "$failures"
