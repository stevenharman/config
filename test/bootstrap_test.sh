#!/usr/bin/env bash
# Tests bootstrap.sh's pure helpers, and lints it for prompts that would
# read the script itself under `curl | bash`.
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

expect "dns_safe_name plain" "boulevardier" "$(dns_safe_name "Boulevardier")"
expect "dns_safe_name apostrophe and spaces" "stevens-macbook-pro" "$(dns_safe_name "Steven's MacBook Pro")"
expect "dns_safe_name curly apostrophe, double space" "stevens-mac" "$(dns_safe_name "Steven’s  Mac")"
expect "dns_safe_name trims hyphens" "mac" "$(dns_safe_name " -Mac- ")"
expect "display_name capitalizes" "Boulevardier" "$(display_name "boulevardier")"
expect "display_name keeps the rest" "MacBook air" "$(display_name "macBook air")"
same_key "ssh-ed25519 AAAAkey me@host.local" "ssh-ed25519 AAAAkey" || fail "same_key should ignore the comment"
same_key "ssh-ed25519 AAAAkey" "ssh-ed25519 AAAAother" && fail "same_key matched different keys"
same_key "" "ssh-ed25519 AAAAkey" && fail "same_key matched an empty key"
expect "key_title" "GitHub [Boulevardier]" "$(key_title "boulevardier")"

stray_reads="$(grep -nE '(^|[^_[:alnum:]])read ' "$root/bootstrap.sh" | grep -v '/dev/tty')"
[[ -z "$stray_reads" ]] || fail "read without /dev/tty: $stray_reads"

grep -E 'rake.* install' "$root/bootstrap.sh" | grep -q '</dev/tty' || fail "rake install doesn't read from /dev/tty"

exit "$failures"
