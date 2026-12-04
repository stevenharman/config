require "json"
require "pathname"

module Setup
  def self.install(linkables:, home_dir:, working_dir:, overwrite_all: ENV.fetch("OVERWRITE_DOTFILES", false))
    TouchId.new(working_dir: working_dir).configure
    Dependencies.install(working_dir: working_dir)

    Dotfiles.setup(
      linkables: linkables,
      home_dir: home_dir,
      working_dir: working_dir, overwrite_all: overwrite_all
    )

    GitSigning.configure(home_dir: home_dir)
    ClaudeGithubMcp.configure(home_dir: home_dir)
  end

  def self.uninstall(linkables:, home_dir:)
    Dotfiles.remove(linkables: linkables, home_dir: home_dir)
  end

  # Runs commands as argv arrays (never through a shell), so they can be faked in tests.
  class Shell
    def run(*cmd)
      system(*cmd) || false
    end

    def capture(*cmd)
      IO.popen(cmd, err: File::NULL, &:read)
    rescue SystemCallError
      ""
    end
  end

  # Lets sudo use Touch ID on macOS. Runs first, so the sudo prompts from
  # installing casks can use it.
  class TouchId
    # The repo's copy, not ~/bin's: on a new Mac, Touch ID runs before the dotfiles are linked.
    def initialize(working_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @script = Pathname(working_dir).join("bin", "enable_sudo_touchid")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def configure
      @shell.run(@script.to_s) if @mac_os
    end
  end

  class Dependencies
    def self.install(working_dir:)
      new(working_dir: working_dir).install
    end

    def initialize(working_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @working_dir = Pathname(working_dir)
      @host = String(host).downcase
      @shell = shell
    end

    def install
      if mac_os?
        brew_bundle
        install_claude_code
      elsif windows?
        puts("🤷 This is Windows and I've not yet bothered to figure out setting up dependencies.")
      else # assumer we're on linux
        install_fzf
        install_oh_my_zsh
        install_nodenv
        install_rbenv

        apt_install(dependency: :bat)
        fixup_stupid_ubuntu_only_bat_naming

        apt_install(dependency: :"git-delta", binary: :delta)
        apt_install(dependency: :"exuberant-ctags", binary: :ctags)
        apt_install(dependency: :ripgrep, binary: :rg)
        apt_install(dependency: :shellcheck)
      end
    end

    private

    attr_reader :host, :shell, :working_dir

    # --no-upgrade: a rerun installs only what's missing and never swaps out
    # anything already installed. Upgrades stay a deliberate `brew upgrade`.
    def brew_bundle
      if shell.capture("which", "brew").strip.empty?
        puts("⚠️  Homebrew not found; run bootstrap.sh first to install it")
        return
      end

      shell.run("brew", "bundle", "--no-upgrade", "--file", working_dir.join("Brewfile").to_s)
    end

    # Anthropic's native installer, not the Homebrew cask: a native install
    # updates itself in the background, and the cask doesn't.
    def install_claude_code
      return if installed?("claude")

      shell.run("bash", "-c", "curl -fsSL https://claude.ai/install.sh | bash")
    end

    def apt_install(dependency:, binary: dependency)
      return if installed?(binary)

      shell.run("sudo", "apt-get", "install", "-y", dependency.to_s)
    end

    # Ubuntu does really stupid shit for this package, apparently:
    # https://github.com/sharkdp/bat?tab=readme-ov-file#on-ubuntu-using-apt
    def fixup_stupid_ubuntu_only_bat_naming
      return if installed?("bat")

      bat_exe = Pathname("~/bin/bat").expand_path

      return if bat_exe.exist? || bat_exe.symlink?

      bat_exe.dirname.mkpath
      bat_exe.make_symlink("/usr/bin/batcat")
    end

    def install_fzf
      fzf_home = Pathname("~/.fzf").expand_path

      unless fzf_home.exist?
        shell.run("git", "clone", "--depth", "1", "https://github.com/junegunn/fzf.git", fzf_home.to_s)
      end

      shell.run(fzf_home.join("install").to_s, "--bin")
    end

    def install_oh_my_zsh
      zsh_home = Pathname(ENV.fetch("ZSH", "~/.oh-my-zsh")).expand_path

      if zsh_home.exist?
        puts("Oh my Zsh is already installed")
        return
      end

      shell.run("bash", "-c", 'sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"')
    end

    def install_nodenv
      # We don't want to return early because nodenv-installer will update nodenv if it's already installed.
      # see: https://github.com/nodenv/nodenv-installer?#nodenv-installer
      shell.run("bash", "-c", "curl -fsSL https://github.com/nodenv/nodenv-installer/raw/HEAD/bin/nodenv-installer | bash")
    end

    def install_rbenv
      # We don't want to return early because rbenv-installer will update rbenv if it's already installed.
      # see: https://github.com/rbenv/rbenv-installer#rbenv-installer
      shell.run("bash", "-c", "curl -fsSL https://github.com/rbenv/rbenv-installer/raw/HEAD/bin/rbenv-installer | bash")
    end

    def installed?(dependency)
      installed = !shell.capture("which", dependency.to_s).strip.empty?
      puts("ℹ️  #{dependency} already installed; skipping") if installed
      installed
    end

    def mac_os?
      /darwin/.match?(host)
    end

    def windows?
      /cygwin|mswin|mingw|bccwin|wince|emx/.match?(host)
    end
  end

  class Dotfiles
    def self.setup(linkables:, home_dir:, working_dir:, overwrite_all:)
      dotfiles = new(home_dir: home_dir, working_dir: working_dir, overwrite_all: overwrite_all)
      dotfiles.setup(linkables: linkables)
    end

    def self.remove(linkables:, home_dir:)
      dotfiles = new(home_dir: home_dir)
      dotfiles.remove(linkables: linkables)
    end

    def initialize(home_dir:, working_dir: Pathname.pwd, overwrite_all: false)
      @home_dir = Pathname(home_dir)
      @working_dir = Pathname(working_dir)
      @overwrite_all = overwrite_all
    end

    def remove(linkables:)
      linkables.each do |linkable|
        target = home_dir.join(linkable)

        # Remove all symlinks created during installation
        if target.symlink?
          target.delete
        end

        # Replace any backups made during installation
        backup = Pathname("#{target}.backup")
        if backup.exist?
          backup.rename(target)
        end
      end
    end

    def setup(linkables:)
      retried = false
      backup_all = false
      skip_all = false

      linkables.each do |linkable|
        skip = false
        overwrite = false
        backup = false

        target = home_dir.join(linkable)
        dotfile = working_dir.join(linkable)

        next if target.symlink? && target.readlink == dotfile

        if target.exist? || target.symlink?
          unless skip_all || overwrite_all || backup_all
            puts "File already exists: #{target}, what do you want to do? [s]kip, [S]kip all, [o]verwrite, [O]verwrite all, [b]ackup, [B]ackup all"
            case $stdin.gets.chomp
            when "o" then overwrite = true
            when "b" then backup = true
            when "O" then self.overwrite_all = true
            when "B" then backup_all = true
            when "S" then skip_all = true
            when "s" then skip = true
            end
          end

          next if skip || skip_all
          target.delete if overwrite || overwrite_all

          if backup || backup_all
            bak = Pathname("#{target}.backup")
            target.rename(bak)
          end
        end

        begin
          target.make_symlink(dotfile)
          retried = false
        rescue Errno::ENOENT
          raise if retried
          retried = true
          dir = target.dirname
          dir.mkpath
          retry
        end
      end
    end

    attr_reader :home_dir, :working_dir
    attr_accessor :overwrite_all
  end

  class GitSigning
    OP_SSH_SIGN_PATHS = [
      "/Applications/1Password.app/Contents/MacOS/op-ssh-sign",
      "/opt/1Password/op-ssh-sign",
    ].freeze

    def self.configure(home_dir:)
      new(home_dir: home_dir).configure
    end

    def initialize(home_dir:)
      @config_path = Pathname(home_dir).join(".gitconfig_signing")
    end

    def configure
      program = find_op_ssh_sign

      if program
        write_config(program)
        puts "✅ Git commit signing enabled (#{program})"
      else
        remove_config
        puts "ℹ️  op-ssh-sign not found; git commit signing disabled"
      end
    end

    private

    attr_reader :config_path

    def find_op_ssh_sign
      OP_SSH_SIGN_PATHS.find { |p| File.executable?(p) } ||
        `which op-ssh-sign 2>/dev/null`.chomp.then { |p| p.empty? ? nil : p }
    end

    def write_config(program)
      config_path.write(<<~CONFIG)
        [gpg "ssh"]
          program = "#{program}"
        [commit]
          gpgSign = true
        [tag]
          forceSignAnnotated = true
      CONFIG
    end

    def remove_config
      config_path.delete if config_path.exist?
    end
  end

  # Registers a user-scope `github` MCP server for Claude Code whose auth header
  # comes from 1Password (via `bin/op-gh-mcp-headers`), and disables the GitHub
  # plugin's server, which expects a static GITHUB_PERSONAL_ACCESS_TOKEN.
  class ClaudeGithubMcp
    SERVER_NAME = "github"
    SERVER_URL = "https://api.githubcopilot.com/mcp/"
    PLUGIN = "github@claude-plugins-official"

    def self.configure(home_dir:)
      new(home_dir: home_dir).configure
    end

    def initialize(home_dir:)
      @helper = Pathname(home_dir).join("bin", "op-gh-mcp-headers")
    end

    def configure
      unless installed?("claude") && installed?("op")
        puts "ℹ️  claude or op not found; skipping Claude Code GitHub MCP setup"
        return
      end

      config = {type: "http", url: SERVER_URL, headersHelper: helper.to_s}

      system("claude", "mcp", "remove", "-s", "user", SERVER_NAME, out: File::NULL, err: File::NULL)
      if system("claude", "mcp", "add-json", "-s", "user", SERVER_NAME, JSON.generate(config), out: File::NULL)
        puts "✅ Claude Code GitHub MCP gets its token from 1Password (#{helper})"
      else
        puts "⚠️  Could not register the Claude Code GitHub MCP server"
      end

      system("claude", "plugin", "disable", "-s", "user", PLUGIN, out: File::NULL, err: File::NULL)
    end

    private

    attr_reader :helper

    def installed?(binary)
      system("which #{binary} > /dev/null 2>&1")
    end
  end
end
