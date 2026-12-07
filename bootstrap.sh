#!/usr/bin/env bash
#
# Sets up a brand-new Mac. Paste this into Terminal:
#
#   curl -fsSL https://raw.githubusercontent.com/stevenharman/config/main/bootstrap.sh | bash
#
# What it does, skipping anything already done:
#
#   1. Offers to rename the Mac.
#   2. Installs Homebrew (and with it, the Xcode Command Line Tools).
#   3. Clones github.com/stevenharman/config into ~/code/stevenharman/config.
#   4. Installs everything in its Brewfile.
#   5. Waits for you to sign in to 1Password (and turn on its SSH agent and
#      CLI) and to the App Store.
#   6. Finds or creates this Mac's GitHub SSH key in 1Password, named
#      "GitHub [<Machine Name>]", and adds it to your GitHub account.
#   7. Runs `rake install` (dotfiles, macOS settings, and the rest).
#   8. Switches the clone to SSH, so you can push.
#   9. Helps add 1Password to Firefox, Chrome and Safari, and opens AutoFill
#      settings so you can turn off Apple's Passwords there.
#
# Safe to run again. To apply later changes, run `rake install` in the repo.
#
# Every prompt reads from /dev/tty, because under `curl | bash` stdin is this
# script. Everything lives in functions and `main` runs last, so a partial
# download can't run half a script.

set -euo pipefail

REPO="${HOME}/code/stevenharman/config"
REPO_HTTPS="https://github.com/stevenharman/config.git"
REPO_SSH="git@github.com:stevenharman/config.git"
GITHUB_KEY="${HOME}/.ssh/github_id.pub"
# The type of key to make in 1Password: ed25519, or rsa2048, rsa3072, or rsa4096.
GITHUB_KEY_TYPE="${GITHUB_KEY_TYPE:-ed25519}"
BOOTSTRAP_TTY="${BOOTSTRAP_TTY:-/dev/tty}" # Prompts take input from the terminal, never stdin.

step() { printf '\n\033[1m==> %s\033[0m\n' "$*"; }
note() { printf '    %s\n' "$*"; }

# "Steven's MacBook Pro" -> "stevens-macbook-pro", "José's Mac" -> "joses-mac":
# what LocalHostName allows. Never empty: a name with no Latin letters is "mac".
dns_safe_name() {
  local name
  name="$(printf '%s' "$1" |
    iconv -c -f UTF-8 -t ASCII//TRANSLIT 2>/dev/null |
    tr '[:upper:]' '[:lower:]' |
    tr ' ' '-' |
    LC_ALL=C tr -cd 'a-z0-9-' |
    tr -s '-' |
    sed -E 's/^-+//; s/-+$//' |
    cut -c1-63 |
    sed -E 's/-+$//')"
  printf '%s' "${name:-mac}"
}

# "boulevardier" -> "Boulevardier"
display_name() {
  printf '%s%s' "$(printf '%s' "${1:0:1}" | tr '[:lower:]' '[:upper:]')" "${1:1}"
}

# The 1Password item (and GitHub key) title for a machine name.
key_title() {
  printf 'GitHub [%s]' "$(display_name "$1")"
}

# True when two public keys match by type and key, ignoring any trailing comment.
same_key() {
  local a b
  a="$(awk '{print $1, $2}' <<<"$1")"
  b="$(awk '{print $1, $2}' <<<"$2")"
  [[ -n "$a" && "$a" == "$b" ]]
}

rename_mac() {
  local current name
  current="$(scutil --get ComputerName)"
  step "This Mac is named \"${current}\""
  read -r -p "    New name, or press Return to keep it: " name <"$BOOTSTRAP_TTY"

  if [[ -z "$name" || "$name" == "$current" ]]; then
    note "Keeping \"${current}\""
    # The shell prompt shows HostName; until it's set, macOS makes one up.
    if ! scutil --get HostName >/dev/null 2>&1; then
      sudo scutil --set HostName "$(dns_safe_name "$current")"
    fi
    return
  fi

  sudo scutil --set LocalHostName "$(dns_safe_name "$name")"
  sudo scutil --set HostName "$(dns_safe_name "$name")"
  sudo scutil --set ComputerName "$name"
  note "Renamed to \"${name}\" ($(dns_safe_name "$name").local)"
}

install_homebrew() {
  local brew_bin
  for brew_bin in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [[ -x "$brew_bin" ]] && break
  done

  if [[ ! -x "$brew_bin" ]]; then
    step "Installing Homebrew"
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" <"$BOOTSTRAP_TTY"
    brew_bin=/opt/homebrew/bin/brew
    [[ -x "$brew_bin" ]] || brew_bin=/usr/local/bin/brew
  fi

  eval "$("$brew_bin" shellenv)"
}

clone_config() {
  if [[ -d "${REPO}/.git" ]]; then
    note "config is already at ${REPO}; leaving it as is"
    return
  fi

  step "Cloning config into ${REPO}"
  mkdir -p "$(dirname "$REPO")"
  git clone "$REPO_HTTPS" "$REPO"
}

bundle_apps() {
  step "Installing apps and tools from the Brewfile"
  # One failing app shouldn't stop the 1Password, GitHub key and setup steps.
  if ! brew bundle --no-upgrade --file "${REPO}/Brewfile"; then
    note "⚠️  Some Brewfile entries didn't install (see above). Continuing; rerun to retry them."
  fi
}

# True once 1Password's CLI can see an account. `op account list` never
# prompts; most other op commands ask in the terminal to add an account.
has_1password_account() {
  local accounts
  accounts="$(op account list --format json 2>/dev/null || true)"
  [[ -n "$accounts" && "$accounts" != "[]" ]]
}

wait_for_1password() {
  until has_1password_account && op vault list >/dev/null 2>&1; do
    step "Set up 1Password and the App Store"
    note "1. Open 1Password and sign in."
    note "2. Settings → Developer: turn on \"Use the SSH agent\" and \"Integrate with 1Password CLI\"."
    note "3. Open the App Store and sign in, so setup can install App Store apps."
    read -r -p "    Press Return when that's done... " _ <"$BOOTSTRAP_TTY"
  done
  note "1Password CLI is connected ✅"
}

# With several 1Password accounts (say, personal and work), ask which one holds
# this Mac's GitHub key. op reads OP_ACCOUNT, so set it to skip the question.
choose_1password_account() {
  local accounts count choice
  [[ -n "${OP_ACCOUNT:-}" ]] && return

  accounts="$(op account list --format json)"
  count="$(jq length <<<"$accounts")"
  [[ "$count" -gt 1 ]] || return 0

  step "Which 1Password account should hold this Mac's GitHub key?"
  jq -r 'to_entries[] | "    \(.key + 1). \(.value.url)"' <<<"$accounts"
  while true; do
    read -r -p "    Number: " choice <"$BOOTSTRAP_TTY" || exit 1
    if [[ "$choice" =~ ^[0-9]+$ ]] && ((choice >= 1 && choice <= count)); then
      break
    fi
  done
  OP_ACCOUNT="$(jq -r ".[$((choice - 1))].url" <<<"$accounts")"
  export OP_ACCOUNT
}

ensure_github_key() {
  local title count public_key
  title="$(key_title "$(scutil --get ComputerName)")"
  step "Making sure 1Password has this Mac's GitHub key, \"${title}\""

  count="$(op item list --categories "SSH Key" --format json |
    jq --arg title "$title" '[.[] | select(.title == $title)] | length')"

  case "$count" in
    0)
      # </dev/null: under `curl | bash` stdin is a pipe, and op refuses piped input for SSH keys.
      op item create --category "SSH Key" --title "$title" --ssh-generate-key "$GITHUB_KEY_TYPE" </dev/null >/dev/null
      note "Created it"
      ;;
    1) note "Found it" ;;
    *)
      echo "1Password has ${count} items titled \"${title}\". Delete the extras and run this again." >&2
      exit 1
      ;;
  esac

  public_key="$(op item get "$title" --fields "public key")"

  mkdir -p "$(dirname "$GITHUB_KEY")"
  chmod 700 "$(dirname "$GITHUB_KEY")"
  if [[ ! -f "$GITHUB_KEY" ]] || ! same_key "$(cat "$GITHUB_KEY")" "$public_key"; then
    printf '%s\n' "$public_key" >"$GITHUB_KEY"
    note "Wrote ${GITHUB_KEY}"
  fi
}

ensure_gh_auth() {
  local status
  # Read the output, not the exit code: gh exits 1 if *any* stored account is broken.
  status="$(gh auth status --hostname github.com 2>&1 || true)"

  if [[ "$status" != *"Logged in to github.com"* ]]; then
    step "Logging in to GitHub"
    gh auth login --hostname github.com --git-protocol ssh --web --skip-ssh-key \
      --scopes admin:public_key <"$BOOTSTRAP_TTY"
  elif [[ "$status" != *"admin:public_key"* ]]; then
    step "Letting gh manage your SSH keys"
    gh auth refresh --hostname github.com --scopes admin:public_key <"$BOOTSTRAP_TTY"
  fi
}

register_github_key() {
  local title key_body
  title="$(key_title "$(scutil --get ComputerName)")"
  key_body="$(awk '{print $2}' "$GITHUB_KEY")"

  if gh api user/keys --jq '.[].key' | grep -qF "$key_body"; then
    note "GitHub already has \"${title}\" ✅"
    return
  fi

  step "Adding \"${title}\" to GitHub"
  gh ssh-key add "$GITHUB_KEY" --title "$title" --type authentication
}

run_setup() {
  step "Running rake install"
  # ~/.local/bin: where the native Claude Code installer puts `claude`, so setup can find it.
  (cd "$REPO" && PATH="${HOME}/.local/bin:${PATH}" "$(brew --prefix)/opt/ruby/bin/rake" install <"$BOOTSTRAP_TTY")
}

switch_origin_to_ssh() {
  local output
  if [[ "$(git -C "$REPO" remote get-url origin)" == "$REPO_SSH" ]]; then
    return
  fi

  output="$(ssh -T -o BatchMode=yes -o StrictHostKeyChecking=accept-new git@github.com 2>&1 || true)"
  if [[ "$output" == *"successfully authenticated"* ]]; then
    git -C "$REPO" remote set-url origin "$REPO_SSH"
    note "config now pushes over SSH ✅"
  else
    note "SSH to GitHub isn't working yet, so config still uses HTTPS. Once it is, run:"
    note "  git -C ${REPO} remote set-url origin ${REPO_SSH}"
  fi
}

# Setup (Setup::ChromeExtensions) asks Chrome to offer 1Password, unless macOS
# blocked it. Firefox would need an enterprise policy, and Safari's must be
# switched on by hand, so offer those.
offer_browser_extensions() {
  local profiles="${HOME}/Library/Application Support/Firefox/Profiles"
  local firefox_1password='{d634138d-c276-4fc8-924b-40a0ea21d284}'
  local chrome_1password='aeblfdkhhhdcdjpifhhbdiojplfjncoa'
  local chrome_note="${HOME}/Library/Application Support/Google/Chrome/External Extensions/${chrome_1password}.json"

  if ! grep -qsF "$firefox_1password" "$profiles"/*/extensions.json; then
    step "Add 1Password to Firefox"
    note "Opening its add-on page; click \"Add to Firefox\"."
    open -a Firefox https://addons.mozilla.org/firefox/addon/1password-x-password-manager/ || true
  fi

  if [[ -f "$chrome_note" ]]; then
    note "Chrome: on its next launch, Chrome asks to turn on 1Password."
  else
    step "Add 1Password to Chrome"
    note "Opening its Chrome Web Store page; click \"Add to Chrome\"."
    open -a "Google Chrome" "https://chromewebstore.google.com/detail/1password-password-manager/${chrome_1password}" || true
  fi

  note "Safari: turn on 1Password under Safari → Settings → Extensions."
}

# Setup makes 1Password an AutoFill provider; turning off Apple's own Passwords
# can't be scripted, so open that pane.
offer_autofill_settings() {
  step "Turn off Apple's password AutoFill"
  note "Opening System Settings → General → AutoFill & Passwords: uncheck \"Passwords\", leave 1Password checked."
  open "x-apple.systempreferences:com.apple.Passwords-Settings.extension" || true
}

# Setup reaches Chrome's and Safari's settings only from a terminal with Full
# Disk Access. Safari's settings folder is readable only with it.
offer_full_disk_access() {
  ls "${HOME}/Library/Containers/com.apple.Safari/Data/Library/Preferences" >/dev/null 2>&1 && return

  step "Give your terminals Full Disk Access"
  note "Opening System Settings → Privacy & Security → Full Disk Access: turn on iTerm and Terminal (add them with +)."
  note "Then quit and reopen them, and run rake install again, so setup can reach Chrome's and Safari's settings."
  open "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles" || true
}

main() {
  rename_mac
  install_homebrew
  clone_config
  bundle_apps
  wait_for_1password
  choose_1password_account
  ensure_github_key
  ensure_gh_auth
  register_github_key
  run_setup # Before the SSH switch: it links common_config, which SSH to GitHub needs.
  switch_origin_to_ssh
  offer_browser_extensions
  offer_autofill_settings
  offer_full_disk_access
  step "All set 🎉"
}

if [[ "${BOOTSTRAP_SOURCE_ONLY:-}" != 1 ]]; then
  main "$@"
fi
