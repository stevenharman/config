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
# Recorded in a file, so calls from inside $(...) subshells count too.
CALLS_FILE="$(mktemp)"
record() { printf '%s;' "$*" >>"$CALLS_FILE"; }
calls() { cat "$CALLS_FILE"; }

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
: >"$CALLS_FILE"
ensure_gh_auth > /dev/null
[[ "$(calls)" != *"auth login"* && "$(calls)" != *"auth refresh"* ]] || fail "ensure_gh_auth re-authenticated a logged-in account with the scope (calls: $(calls))"

GH_STATUS="  X Failed to log in to github.com account stevenharman (keyring)"
: >"$CALLS_FILE"
ensure_gh_auth > /dev/null
[[ "$(calls)" == *"auth login"* ]] || fail "ensure_gh_auth didn't log in after a failed login (calls: $(calls))"

GH_STATUS="  ✓ Logged in to github.com account stevenharman (keyring)
  - Token scopes: 'gist', 'read:org', 'repo'"
GH_STATUS_RC=0
: >"$CALLS_FILE"
ensure_gh_auth > /dev/null
[[ "$(calls)" == *"auth refresh"* && "$(calls)" != *"auth login"* ]] || fail "ensure_gh_auth didn't add the missing scope (calls: $(calls))"

brew() { record brew "$@"; return 1; }
bundle_apps > /dev/null 2>&1 || fail "bundle_apps stopped bootstrap when brew bundle failed"
unset -f brew

# Naming: the prompt shows HostName, so set it along with the other two names.
scratch="$(mktemp -d)"
# shellcheck disable=SC2032 # The fake sudo below runs this function.
scutil() {
  record scutil "$@"
  case "$1 $2" in
    "--get ComputerName") echo "Margarita" ;;
    "--get HostName") [[ -n "${HOST_NAME:-}" ]] && echo "$HOST_NAME" || return 1 ;;
  esac
}
sudo() { "$@"; }

printf 'Old Fashioned\n' > "${scratch}/answer"
: >"$CALLS_FILE"
BOOTSTRAP_TTY="${scratch}/answer" rename_mac > /dev/null
[[ "$(calls)" == *"scutil --set HostName old-fashioned"* ]] || fail "rename_mac didn't set HostName (calls: $(calls))"

unset HOST_NAME
: >"$CALLS_FILE"
rename_mac > /dev/null
[[ "$(calls)" == *"scutil --set HostName margarita"* ]] || fail "rename_mac didn't fill in an unset HostName (calls: $(calls))"

HOST_NAME="margarita.example.com"
: >"$CALLS_FILE"
rename_mac > /dev/null
[[ "$(calls)" != *"--set"* ]] || fail "rename_mac changed names though you kept them (calls: $(calls))"
unset HOST_NAME
unset -f scutil sudo
rm -rf "$scratch"

# Firefox: offer the 1Password add-on only when no profile has it.
open() { record open "$@"; }
fake_home="$(mktemp -d)"
profiles="${fake_home}/Library/Application Support/Firefox/Profiles"

: >"$CALLS_FILE"
HOME="$fake_home" offer_browser_extensions > /dev/null
[[ "$(calls)" == *"open -a Firefox https://addons.mozilla.org/firefox/addon/1password-x-password-manager/"* ]] ||
  fail "didn't open the Firefox add-on page when Firefox lacks 1Password (calls: $(calls))"

mkdir -p "${profiles}/abc.default-release"
printf '{"addons":[{"id":"{d634138d-c276-4fc8-924b-40a0ea21d284}"}]}' > "${profiles}/abc.default-release/extensions.json"
: >"$CALLS_FILE"
HOME="$fake_home" offer_browser_extensions > /dev/null
[[ "$(calls)" != *"addons.mozilla.org"* ]] || fail "opened the add-on page though Firefox already has 1Password (calls: $(calls))"

# Chrome: open the Web Store page only when setup couldn't leave Chrome its note.
chrome_web_store="https://chromewebstore.google.com/detail/1password-password-manager/aeblfdkhhhdcdjpifhhbdiojplfjncoa"
[[ "$(calls)" == *"open -a Google Chrome ${chrome_web_store}"* ]] ||
  fail "didn't open the Chrome Web Store page when setup couldn't write Chrome's file (calls: $(calls))"

external="${fake_home}/Library/Application Support/Google/Chrome/External Extensions"
mkdir -p "$external"
touch "${external}/aeblfdkhhhdcdjpifhhbdiojplfjncoa.json"
: >"$CALLS_FILE"
HOME="$fake_home" offer_browser_extensions > /dev/null
[[ "$(calls)" != *"chromewebstore"* ]] || fail "opened the Chrome Web Store page though Chrome will offer 1Password (calls: $(calls))"

: >"$CALLS_FILE"
offer_autofill_settings > /dev/null
[[ "$(calls)" == *"open x-apple.systempreferences:com.apple.Passwords-Settings.extension"* ]] ||
  fail "didn't open AutoFill & Passwords settings (calls: $(calls))"
grep -A30 '^main()' "$root/bootstrap.sh" | grep -q '^  offer_autofill_settings' || fail "main doesn't call offer_autofill_settings"

# Full Disk Access: offer the pane unless this terminal already has it.
fda_home="$(mktemp -d)"
: >"$CALLS_FILE"
HOME="$fda_home" offer_full_disk_access > /dev/null
[[ "$(calls)" == *"open x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles"* ]] ||
  fail "didn't open Full Disk Access settings (calls: $(calls))"

mkdir -p "${fda_home}/Library/Containers/com.apple.Safari/Data/Library/Preferences"
: >"$CALLS_FILE"
HOME="$fda_home" offer_full_disk_access > /dev/null
[[ "$(calls)" != *"Privacy_AllFiles"* ]] || fail "opened Full Disk Access though this terminal has it (calls: $(calls))"
rm -rf "$fda_home"
grep -A30 '^main()' "$root/bootstrap.sh" | grep -q '^  offer_full_disk_access' || fail "main doesn't call offer_full_disk_access"
unset -f open
rm -rf "$fake_home"

# 1Password: wait without letting op prompt in the terminal, then pick an account.
scratch="$(mktemp -d)"
OP_ACCOUNTS='[]'
op() {
  record op "$@"
  case "$1 $2" in
    "account list")
      # The first check finds no account; the app gets set up during the pause.
      if [[ -e "${scratch}/checked" ]]; then printf '%s\n' "$OP_ACCOUNTS"; else touch "${scratch}/checked"; echo '[]'; fi ;;
    "vault list") return 0 ;;
  esac
}

OP_ACCOUNTS='[{"url":"personal.1password.com","account_uuid":"AAA"}]'
: >"$CALLS_FILE"
wait_for_1password > /dev/null
[[ "$(calls)" == *"op account list"* ]] || fail "wait_for_1password didn't check accounts with op account list (calls: $(calls))"
[[ "$(calls)" != "op vault list"* ]] || fail "wait_for_1password ran op vault list before any account existed; it prompts (calls: $(calls))"
[[ "$(grep -o 'op account list' <<<"$(calls)" | wc -l | tr -d ' ')" == 2 ]] || fail "wait_for_1password didn't wait for an account (calls: $(calls))"

unset OP_ACCOUNT
: >"$CALLS_FILE"
choose_1password_account > /dev/null
[[ -z "${OP_ACCOUNT:-}" ]] || fail "choose_1password_account set OP_ACCOUNT with only one account"

OP_ACCOUNTS='[{"url":"personal.1password.com","account_uuid":"AAA"},{"url":"work.1password.com","account_uuid":"BBB"}]'
printf '1\n' > "${scratch}/answer"
BOOTSTRAP_TTY="${scratch}/answer" choose_1password_account > /dev/null
expect "choose_1password_account picks the chosen account" "personal.1password.com" "${OP_ACCOUNT:-}"

OP_ACCOUNT="work.1password.com"
printf '1\n' > "${scratch}/answer"
BOOTSTRAP_TTY="${scratch}/answer" choose_1password_account > /dev/null
expect "choose_1password_account keeps an OP_ACCOUNT you set" "work.1password.com" "$OP_ACCOUNT"
unset OP_ACCOUNT

# The GitHub key: made in 1Password as ed25519 unless GITHUB_KEY_TYPE says
# otherwise, and written to a file whose name doesn't depend on its type.
op() {
  record op "$@"
  case "$1 $2" in
    "item list") echo '[]' ;;
    "item get") echo "ssh-rsa AAAAnewkey" ;;
  esac
}
scutil() { echo "boulevardier"; }
fake_home="$(mktemp -d)"
: >"$CALLS_FILE"
GITHUB_KEY="${fake_home}/.ssh/github_id.pub" ensure_github_key > /dev/null
[[ "$(calls)" == *"--ssh-generate-key ed25519"* ]] || fail "ensure_github_key didn't make an ed25519 key by default (calls: $(calls))"
expect "ensure_github_key writes the public key" "ssh-rsa AAAAnewkey" "$(cat "${fake_home}/.ssh/github_id.pub")"
: >"$CALLS_FILE"
GITHUB_KEY_TYPE=rsa4096 GITHUB_KEY="${fake_home}/.ssh/github_id.pub" ensure_github_key > /dev/null
[[ "$(calls)" == *"--ssh-generate-key rsa4096"* ]] || fail "ensure_github_key ignored GITHUB_KEY_TYPE (calls: $(calls))"
rm -rf "$fake_home"

expect "bootstrap writes the GitHub key where common_config looks" \
  '${HOME}/.ssh/github_id.pub' "$(sed -n 's/^GITHUB_KEY="\(.*\)"$/\1/p' "$root/bootstrap.sh")"
[[ "$(grep -c 'github_id\.pub' "$root/.ssh/common_config")" -ge 2 ]] ||
  fail "common_config doesn't look for the GitHub key at ~/.ssh/github_id.pub"
grep -q 'github_id_ed25519' "$root/.ssh/common_config" && fail "common_config still names the key by its type"

unset -f op
rm -rf "$scratch"

# Under `curl | bash` stdin is a pipe, and op rejects piped input when creating
# SSH Key items, so the create must read from /dev/null.
grep 'op item create' "$root/bootstrap.sh" | grep -q '</dev/null' ||
  fail "op item create doesn't read from /dev/null; under curl | bash it fails on the piped stdin"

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

rm -f "$CALLS_FILE"
exit "$failures"
