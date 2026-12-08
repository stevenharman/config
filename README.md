# My config files

## 🍎 New Mac

On a brand-new Mac, after creating your user, paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/stevenharman/config/main/bootstrap.sh | bash
```

It skips anything already done, and stops to ask for a few things along the way:

1. Whether to rename the Mac, and your password (`sudo`) if you do.
1. Whatever the Homebrew installer asks for.
1. Signing in to 1Password, then turning on **Settings → Developer → Use the SSH agent** and **Integrate with 1Password CLI**.
1. Signing in to the App Store, so App Store apps in the `Brewfile` can install.
1. Logging in to GitHub in the browser (`gh auth login`).

Along the way it creates this Mac's own GitHub SSH key in 1Password, named `GitHub [<Machine Name>]`, adds it to GitHub, and finishes with `rake install`.

### Replacing the GitHub key

The key's public half lives at `~/.ssh/github_id.pub`, a name that doesn't say what type of key it is, so a new key of any type can take its place. To replace this Mac's key:

1. In 1Password, delete or archive `GitHub [<Machine Name>]`.
1. Run bootstrap again. It makes a new Ed25519 key unless you name another type, one of `rsa2048`, `rsa3072` or `rsa4096`:

   ```bash
   curl -fsSL https://raw.githubusercontent.com/stevenharman/config/main/bootstrap.sh | GITHUB_KEY_TYPE=rsa4096 bash
   ```

1. On GitHub, under **Settings → SSH and GPG keys**, delete the old key.

At the end it helps add 1Password to Firefox, Chrome and Safari, and opens **System Settings → General → AutoFill & Passwords** so you can uncheck Apple's Passwords; setup already turns on 1Password there.

It also opens **Full Disk Access** so you can turn it on for iTerm and Terminal. Without it, setup can't reach Chrome's or Safari's settings, so Safari's own AutoFill stays on and its web developer tools stay off. After turning it on, quit and reopen them, and run `rake install` again.

After that, apply new settings or apps by running `rake install` in this repo.
It only installs what's missing; upgrading is a separate, deliberate `brew upgrade`.

## ⚙️ Setup

Installation is as easy as `ln -s`.
Seriously, that's about all that's going on here.
Each of these dotfiles is symlinked into your home (`~`) directory.
From there, the OS takes over.

```bash
rake install
```

If there's an existing file/symlink, you'll be prompted to _skip_, _overwrite_, or _backup_ before proceeding.
If you know you want to overwrite everything and not be prompted,

```bash
# Force overwriting everything
OVERWRITE_DOTFILES=true rake install
```

### 🚧 Windows

The following rake task will tweak a few of the default configs to better behave on Windows.
I don't use Windows these days, so no guarantees.
If it breaks, feel free to keep both pieces.

```bash
rake install:windows
```

## 🧩 Dependencies

External dependencies (e.g., `ctags`, `fzf`, etc…) are managed via [Homebrew](https://brew.sh).
To install the (currently known) dependencies,

```bash
brew bundle
```

## 🪝 Git hooks

`.git_template/hooks` holds hooks that `git` copies into a repo's `.git/hooks` whenever you `git init` or `git clone` (via `init.templateDir` in `.gitconfig`).
They mostly keep a `ctags` index fresh and run `bundle` after a checkout that touches the `Gemfile`.

The hooks resolve paths with `git rev-parse --git-path …` rather than hardcoding `.git/…`, so they also work inside a linked worktree — where `.git` is a file, not a directory.
`post-checkout` additionally copies untracked, per-worktree local files (`.env.local`, `.env.test.local`, `.env.development.local`) from the main worktree when `git worktree add` creates a new tree.

### Refreshing existing repos

`init.templateDir` only applies at init/clone time and never overwrites hooks that already exist, so repos you already have won't pick up hook changes.
`refresh-git-hooks` syncs the current template hooks into them:

```bash
refresh-git-hooks              # dry run against the current dir
refresh-git-hooks ~/code       # dry run against a specific root (recurses)
refresh-git-hooks --apply      # actually write the changes
```

It backs up anything it replaces to `<name>.pre-refresh`, leaves foreign hooks (Husky, lefthook, overcommit, …) alone unless given `--force`, and skips nested/vendored repos (submodules, Vim-Plug plugins, …).

## 🤖 Claude Code GitHub MCP

`rake install` registers a user-scope `github` MCP server for Claude Code and disables the GitHub plugin's version, which needs a static `GITHUB_PERSONAL_ACCESS_TOKEN`.
The new server gets its `Authorization` header from `bin/op-gh-mcp-headers`, which asks 1Password's `gh` Shell Plugin for a token.
Claude Code runs the helper from the session's project directory, so the nearest `.op/plugins/gh.json` picks the PAT, just as it does for `gh`.
The step is skipped when `claude` or `op` isn't installed.
