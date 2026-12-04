# adopt: take over apps that were installed by hand, rather than failing.
cask_args appdir: "/Applications", adopt: true

tap "heroku/brew"
tap "universal-ctags/universal-ctags"

brew "ack"
brew "bat"
brew "fzf"
brew "universal-ctags/universal-ctags/universal-ctags", args: ["HEAD"], trusted: true
brew "pv"
brew "ripgrep"
brew "tree"
brew "wget"

brew "gh"
brew "git"
brew "git-delta"
brew "heroku/brew/heroku", trusted: true

brew "openssl"
brew "rbenv"
brew "rbenv-bundler-ruby-version"
brew "rbenv-ctags"
brew "rbenv-default-gems"
brew "ruby-build"
brew "ruby"
brew "nodenv"
brew "node-build"
brew "node"
brew "yarn"

brew "graphicsmagick"
brew "imagemagick"
brew "jq"

brew "postgresql@19" # Keep this version in sync with $PATH-munging in .profile
brew "redis"

brew "shellcheck"
cask "terraform-linters/tap/tflint", trusted: true

if OS.mac?
  brew "coreutils" # Necessary to build native exensions in newer macOS's. 🤷

  cask "1password"
  cask "1password-cli"
  cask "alfred"
  cask "backblaze" # Opens its own installer; finish there.
  cask "dash"
  cask "dropbox" # Some app settings sync through Dropbox.
  cask "firefox"
  cask "google-chrome"
  cask "iterm2@beta"
  cask "kaleidoscope"
  cask "macvim-app"
  cask "mimestream"
  cask "postico"
  cask "signal"
  cask "slack"
  cask "xnapper"
end
