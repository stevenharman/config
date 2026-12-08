require "json"
require "pathname"
require "uri"

module Setup
  # Things setup couldn't finish. Each prints when it happens, in color in a
  # terminal, and again at the end, so it doesn't scroll away.
  module Report
    TODO = 33 # yellow
    FAILED = 31 # red
    @items = []

    class << self
      attr_reader :items

      # Something you need to do, after which you run rake install again.
      def todo(message, io: $stdout) = add("👉 #{message}", TODO, io)

      def failed(message, io: $stdout) = add("❌ #{message}", FAILED, io)

      def summary(io: $stdout)
        return if items.empty?

        io.puts
        io.puts color("Still to do:", 1, io)
        items.each { |line, code| io.puts color("  #{line}", code, io) }
      end

      def reset = items.clear

      private

      def add(line, code, io)
        items << [line, code]
        io.puts color(line, code, io)
      end

      def color(text, code, io)
        (io.tty? && !ENV["NO_COLOR"]) ? "\e[#{code}m#{text}\e[0m" : text
      end
    end
  end

  def self.install(linkables:, home_dir:, working_dir:, overwrite_all: ENV.fetch("OVERWRITE_DOTFILES", false))
    TouchId.new(working_dir: working_dir).configure
    Dependencies.install(working_dir: working_dir)
    OhMyZsh.new(home_dir: home_dir).install
    LatestRuby.new.apply

    Dotfiles.setup(
      linkables: linkables,
      home_dir: home_dir,
      working_dir: working_dir, overwrite_all: overwrite_all
    )

    SshConfig.new(home_dir: home_dir).tap do |ssh|
      ssh.ensure_include
      ssh.rename_github_key
    end
    MacOSDefaults.new.apply
    DockApps.new.apply
    DefaultMailApp.new.apply
    MimestreamShortcuts.new(home_dir: home_dir).apply
    CapsLockToControl.new(home_dir: home_dir).apply
    ChromeExtensions.new(home_dir: home_dir).apply
    OnePasswordAutoFill.new.apply
    SafariSettings.new(home_dir: home_dir).apply
    ITerm2Prefs.new(home_dir: home_dir).apply
    TerminalCloseOnExit.new.apply
    HerokuCompletions.new(home_dir: home_dir).apply

    GitSigning.configure(home_dir: home_dir)
    ClaudeGithubMcp.configure(home_dir: home_dir)
  ensure
    Report.summary
  end

  def self.uninstall(linkables:, home_dir:)
    Dotfiles.remove(linkables: linkables, home_dir: home_dir)
  end

  # Runs commands as argv arrays (never through a shell), so they can be faked in tests.
  class Shell
    def run(*cmd, **options)
      system(*cmd, **options) || false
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
        Report.failed("Homebrew not found; run bootstrap.sh first to install it")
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

        next if already_linked?(target, dotfile)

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

    private

    # Linked directly, or reached through a linked parent directory (e.g. ~/.bundle -> repo/.bundle).
    def already_linked?(target, dotfile)
      return true if target.symlink? && target.readlink == dotfile

      target.exist? && dotfile.exist? && target.realpath == dotfile.realpath
    end
  end

  # macOS preferences. Writes only what differs, and restarts each affected
  # process at most once, so a rerun on a configured Mac does nothing.
  class MacOSDefaults
    Setting = Data.define(:domain, :key, :type, :value, :restart) do
      # How `defaults read` prints the value: bools come back as 1 or 0.
      def as_read
        return value.to_s unless type == "-bool"

        value ? "1" : "0"
      end

      def as_written = value.to_s
    end

    SETTINGS = [
      Setting.new(domain: "com.apple.dock", key: "autohide", type: "-bool", value: true, restart: "Dock"),
      Setting.new(domain: "com.apple.dock", key: "tilesize", type: "-int", value: 48, restart: "Dock"),
      Setting.new(domain: "com.apple.dock", key: "magnification", type: "-bool", value: true, restart: "Dock"),
      Setting.new(domain: "com.apple.dock", key: "largesize", type: "-int", value: 128, restart: "Dock"),
      # No "Suggested and recent apps" section: the Dock shows pinned and running apps only.
      Setting.new(domain: "com.apple.dock", key: "show-recents", type: "-bool", value: false, restart: "Dock"),
      # Keyboard → Keyboard navigation: Tab moves focus to every control, not just text fields.
      Setting.new(domain: "NSGlobalDomain", key: "AppleKeyboardUIMode", type: "-int", value: 2, restart: nil)
    ].freeze

    def initialize(host: RbConfig::CONFIG["host"], shell: Shell.new, settings: SETTINGS)
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
      @settings = settings
    end

    def apply
      return unless @mac_os

      changed = @settings.reject { |setting| current(setting) == setting.as_read }
      changed.each do |setting|
        @shell.run("defaults", "write", setting.domain, setting.key, setting.type, setting.as_written)
      end
      changed.filter_map(&:restart).uniq.each { |process| @shell.run("killall", process) }

      dark_mode
    end

    private

    def current(setting)
      @shell.capture("defaults", "read", setting.domain, setting.key).strip
    end

    # Always Dark, never Auto: with Auto on, the Mac reads as Dark at night but
    # turns light by day, so clear Auto too. System Events switches immediately;
    # `defaults write` alone waits for the next login.
    def dark_mode
      auto = @shell.capture("defaults", "read", "-g", "AppleInterfaceStyleSwitchesAutomatically").strip == "1"
      dark = @shell.capture("defaults", "read", "-g", "AppleInterfaceStyle").strip == "Dark"
      return if dark && !auto

      @shell.run("defaults", "delete", "-g", "AppleInterfaceStyleSwitchesAutomatically") if auto
      @shell.run("osascript", "-e",
        'tell application "System Events" to tell appearance preferences to set dark mode to true')
    end
  end

  # The Dock pins only these apps, next to Finder, which is always there.
  # Anything else shows up while it's running. Apps a Mac lacks are skipped.
  class DockApps
    APPS = [
      "/System/Applications/System Settings.app",
      "/System/Applications/iPhone Mirroring.app"
    ].freeze

    def initialize(host: RbConfig::CONFIG["host"], shell: Shell.new, apps: APPS, exists: ->(path) { File.exist?(path) })
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
      @apps = apps
      @exists = exists
    end

    def apply
      return unless @mac_os

      wanted = @apps.select(&@exists)
      return if pinned == wanted

      @shell.run("defaults", "write", "com.apple.dock", "persistent-apps", "-array", *wanted.map { |app| tile(app) })
      @shell.run("killall", "Dock")
      puts "✅ The Dock now pins only #{wanted.map { |app| File.basename(app, ".app") }.join(" and ")}"
    end

    private

    # The pinned apps' paths, in order, from the URLs the Dock stores.
    def pinned
      @shell.capture("defaults", "read", "com.apple.dock", "persistent-apps")
        .scan(%r{"_CFURLString" = "file://([^"]+)"})
        .map { |(path)| URI.decode_uri_component(path).chomp("/") }
    end

    # A Dock tile in the form `defaults write -array` takes, as the Dock writes it.
    def tile(app)
      url = "file://#{app.split("/").map { |part| URI.encode_uri_component(part) }.join("/")}/"
      "<dict><key>tile-data</key><dict><key>file-data</key><dict>" \
        "<key>_CFURLString</key><string>#{url}</string>" \
        "<key>_CFURLStringType</key><integer>15</integer>" \
        "</dict></dict><key>tile-type</key><string>file-tile</string></dict>"
    end
  end

  # Mimestream opens mailto: links, which is what System Settings and Mail
  # mean by the default email reader. Only once Mimestream is installed.
  class DefaultMailApp
    APP_ID = "com.mimestream.Mimestream"
    APP = "/Applications/Mimestream.app"
    READ = 'ObjC.import("CoreServices"); ' \
      'ObjC.unwrap(ObjC.castRefToObject($.LSCopyDefaultHandlerForURLScheme($("mailto"))))'
    WRITE = 'ObjC.import("CoreServices"); ' \
      "$.LSSetDefaultHandlerForURLScheme($(\"mailto\"), $(\"#{APP_ID}\"))"

    def initialize(host: RbConfig::CONFIG["host"], shell: Shell.new, installed: -> { File.exist?(APP) })
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
      @installed = installed
    end

    def apply
      return unless @mac_os && @installed.call
      return if javascript(READ).strip.casecmp?(APP_ID)

      javascript(WRITE)
      puts "✅ Mimestream is now the default email app"
    end

    private

    def javascript(script) = @shell.capture("osascript", "-l", "JavaScript", "-e", script)
  end

  # Caps Lock becomes Control on the built-in keyboard, saved the way System
  # Settings → Keyboard → Modifier Keys saves it, and applied right away.
  # macOS keeps that setting per keyboard; set others in System Settings.
  class CapsLockToControl
    OLD_LABEL = "com.stevenharman.capslock-to-control"
    CAPS_LOCK = 0x700000039
    CONTROL = 0x7000000E4 # What Modifier Keys writes for Control.
    BUILT_IN = '{"Built-In":1,"PrimaryUsagePage":1,"PrimaryUsage":6}'
    SETTINGS = "System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys"

    def initialize(home_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @old_plist = Pathname(home_dir).join("Library", "LaunchAgents", "#{OLD_LABEL}.plist")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os

      remove_old_login_item
      keyboard = built_in_keyboard
      if keyboard.nil?
        Report.todo("No built-in keyboard; set Caps Lock to Control under #{SETTINGS}")
      elsif !already_set?(keyboard)
        set(keyboard)
        puts "✅ Caps Lock is now Control on the built-in keyboard (other keyboards: #{SETTINGS})"
      end
    end

    private

    # Before Modifier Keys, a login item reapplied the mapping at each login.
    def remove_old_login_item
      return unless @old_plist.exist?

      @shell.run("launchctl", "bootout", "gui/#{Process.uid}/#{OLD_LABEL}", err: File::NULL)
      @old_plist.delete
    end

    def built_in_keyboard
      row = @shell.capture("hidutil", "list", "--matching", BUILT_IN)
        .lines.drop_while { |line| !line.start_with?("Services:") }
        .find { |line| line.match?(/\A0x\h+\s+0x\h+\s/) }
      row && row.split.first(2).map { |id| Integer(id, 16) }
    end

    def key(keyboard)
      vendor, product = keyboard
      "com.apple.keyboard.modifiermapping.#{vendor}-#{product}-0"
    end

    def already_set?(keyboard)
      current = @shell.capture("defaults", "-currentHost", "read", "-g", key(keyboard))
      current.include?("HIDKeyboardModifierMappingSrc = #{CAPS_LOCK};") &&
        current.include?("HIDKeyboardModifierMappingDst = #{CONTROL};")
    end

    def set(keyboard)
      vendor, product = keyboard
      mapping = "<dict><key>HIDKeyboardModifierMappingDst</key><integer>#{CONTROL}</integer>" \
        "<key>HIDKeyboardModifierMappingSrc</key><integer>#{CAPS_LOCK}</integer></dict>"
      @shell.run("defaults", "-currentHost", "write", "-g", key(keyboard), "-array", mapping)
      @shell.run("hidutil", "property", "--matching", JSON.generate(VendorID: vendor, ProductID: product),
        "--set", JSON.generate(UserKeyMapping: [{HIDKeyboardModifierMappingSrc: CAPS_LOCK, HIDKeyboardModifierMappingDst: CONTROL}]),
        out: File::NULL)
    end
  end

  # .zshrc loads Oh My Zsh from ~/.oh-my-zsh; its theme comes from this repo's
  # .zsh/custom. Oh My Zsh updates itself after this.
  class OhMyZsh
    URL = "https://github.com/ohmyzsh/ohmyzsh.git"

    def initialize(home_dir:, shell: Shell.new)
      @dir = Pathname(home_dir).join(".oh-my-zsh")
      @shell = shell
    end

    def install
      return if @dir.exist?

      puts "Installing Oh My Zsh"
      @shell.run("git", "clone", "--depth=1", URL, @dir.to_s) ||
        Report.failed("Couldn't install Oh My Zsh; clone #{URL} into #{@dir}")
    end
  end

  # iTerm2 loads its settings from a folder in Dropbox and saves changes back
  # there. iTerm2 saves its own settings when it quits, so it must be closed
  # while we write these; and Dropbox has to be signed in for the folder to exist.
  class ITerm2Prefs
    DOMAIN = "com.googlecode.iterm2"

    def initialize(home_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @folder = Pathname(home_dir).join("Library", "CloudStorage", "Dropbox-Personal", "iTerm2")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os

      changes = settings.reject { |key, _, value| read(key) == value }
      return if changes.empty?

      if !@folder.directory?
        Report.todo("iTerm2's settings folder isn't here yet (#{@folder}); sign in to Dropbox, then run rake install again")
      elsif running?
        Report.todo("Quit iTerm2, then run rake install again from another terminal, to load iTerm2's settings from Dropbox")
      else
        changes.each { |key, type, value| @shell.run("defaults", "write", DOMAIN, key, type, written(type, value)) }
        puts "✅ iTerm2 loads its settings from #{@folder}"
      end
    end

    private

    # [key, type, value as `defaults read` prints it]
    def settings
      [
        ["PrefsCustomFolder", "-string", @folder.to_s],
        ["LoadPrefsFromCustomFolder", "-bool", "1"],
        # Save changes to the folder automatically, without asking.
        ["NoSyncNeverRemindPrefsChangesLostForFile", "-bool", "1"],
        ["NoSyncNeverRemindPrefsChangesLostForFile_selection", "-int", "2"]
      ]
    end

    def read(key)
      @shell.capture("defaults", "read", DOMAIN, key).strip
    end

    def written(type, value)
      (type == "-bool") ? (value == "1").to_s : value
    end

    # Asks by app ID; this doesn't launch iTerm2.
    def running?
      @shell.capture("osascript", "-e", %(application id "#{DOMAIN}" is running)).strip == "true"
    end
  end

  # Terminal.app closes a window or tab when its shell exits (Ctrl-D), via the
  # default profile's "When the shell exits: Close if the shell exited cleanly".
  # Terminal saves each profile whole, so change the one key inside the saved
  # profile: writing the key alone would replace the profile and break it.
  class TerminalCloseOnExit
    DOMAIN = "com.apple.Terminal"
    CLOSE_IF_CLEAN = "1"
    READ = %(defaults export #{DOMAIN} - | plutil -extract "$1" raw -o - -)
    WRITE = <<~SH
      set -eo pipefail
      file="$(mktemp)"
      trap 'rm -f "$file"' EXIT
      defaults export #{DOMAIN} - | plutil -replace "$1" -integer #{CLOSE_IF_CLEAN} -o "$file" -
      defaults import #{DOMAIN} "$file"
    SH

    def initialize(host: RbConfig::CONFIG["host"], shell: Shell.new)
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os

      profile = @shell.capture("defaults", "read", DOMAIN, "Default Window Settings").strip
      profile = "Basic" if profile.empty?
      key = "Window Settings.#{profile}.shellExitAction"
      return if read(key) == CLOSE_IF_CLEAN

      if read("Window Settings.#{profile}.name").empty?
        Report.todo("Terminal hasn't saved its \"#{profile}\" profile yet; open Terminal once, then run rake install again")
      elsif @shell.run("bash", "-c", WRITE, "_", key, err: File::NULL)
        puts "✅ Terminal closes a tab when its shell exits"
        # An open Terminal keeps the old setting until it restarts.
        Report.todo("Quit Terminal (⌘Q) and reopen it so tabs close on Ctrl-D") if running?
      else
        Report.failed("Couldn't set Terminal to close a tab when its shell exits; set it in Terminal → Settings → Profiles → Shell")
      end
    end

    private

    def read(path)
      @shell.capture("bash", "-c", READ, "_", path).strip
    end

    # Asks by app ID; this doesn't launch Terminal.
    def running?
      @shell.capture("osascript", "-e", %(application id "#{DOMAIN}" is running)).strip == "true"
    end
  end

  # .zshrc loads Heroku's zsh completions and warns in every new shell when
  # they're missing. Building them needs no login; with no login, Heroku leaves
  # app names out of the completions.
  class HerokuCompletions
    def initialize(home_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @zsh_setup = Pathname(home_dir).join("Library", "Caches", "heroku", "autocomplete", "zsh_setup")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os
      return if @zsh_setup.exist?
      return if @shell.capture("which", "heroku").strip.empty?

      @shell.run("heroku", "autocomplete", "--refresh-cache", in: File::NULL, out: File::NULL, err: File::NULL)
      if @zsh_setup.exist?
        puts "✅ Heroku shell completions are set up"
      else
        Report.todo("Couldn't set up Heroku's shell completions; run heroku autocomplete zsh")
      end
    end
  end

  # rbenv's global Ruby is the newest stable release. ruby-build only knows
  # Rubies as new as itself, so it's the one formula upgraded here; brew bundle
  # leaves everything else as it is.
  class LatestRuby
    def initialize(shell: Shell.new)
      @shell = shell
    end

    def apply
      return unless installed?("rbenv")

      upgrade_ruby_build
      latest = latest_ruby
      return Report.failed("Couldn't find the latest Ruby in rbenv install --list") if latest.nil?

      unless installed_rubies.include?(latest)
        puts "Installing Ruby #{latest}; this takes a few minutes"
        unless @shell.run("rbenv", "install", latest, in: File::NULL)
          return Report.failed("Couldn't install Ruby #{latest}; try rbenv install #{latest}")
        end
      end

      current = @shell.capture("rbenv", "global").strip
      return if current == latest

      @shell.run("rbenv", "global", latest)
      puts "✅ Ruby #{latest} is rbenv's global Ruby (was #{current})"
    end

    private

    def upgrade_ruby_build
      return unless installed?("brew")
      return if @shell.capture("brew", "outdated", "--quiet", "ruby-build").strip.empty?

      @shell.run("brew", "upgrade", "ruby-build")
    end

    # Plain version numbers are MRI; the newest stable one wins.
    def latest_ruby
      @shell.capture("rbenv", "install", "--list").lines.map(&:strip)
        .grep(/\A\d+\.\d+\.\d+\z/)
        .max_by { |version| Gem::Version.new(version) }
    end

    def installed_rubies
      @shell.capture("rbenv", "versions", "--bare").lines.map(&:strip)
    end

    def installed?(binary)
      !@shell.capture("which", binary).strip.empty?
    end
  end

  # Turns off Safari's own AutoFill (Safari → Settings → AutoFill), so 1Password
  # fills instead, and turns on its web developer tools (Safari → Settings →
  # Advanced → Show features for web developers). Safari keeps its settings in
  # its container, which a terminal can reach only with Full Disk Access.
  class SafariSettings
    DOMAIN = "com.apple.Safari"
    Group = Data.define(:keys, :value, :done, :fail, :manual)
    GROUPS = [
      Group.new(
        keys: %w[AutoFillPasswords AutoFillCreditCardData AutoFillFromAddressBook AutoFillMiscellaneousForms],
        value: false,
        done: "Safari's AutoFill is off; 1Password fills instead",
        fail: "Couldn't turn off Safari's AutoFill",
        manual: "turn it off under Safari → Settings → AutoFill"
      ),
      Group.new(
        keys: %w[
          IncludeDevelopMenu
          WebKitDeveloperExtrasEnabledPreferenceKey
          com.apple.Safari.ContentPageGroupIdentifier.WebKit2DeveloperExtrasEnabled
        ],
        value: true,
        done: "Safari's web developer tools are on",
        fail: "Couldn't turn on Safari's web developer tools",
        manual: "turn on Show features for web developers under Safari → Settings → Advanced"
      )
    ].freeze

    def initialize(home_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @prefs = Pathname(home_dir).join("Library", "Containers", DOMAIN, "Data", "Library", "Preferences")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os

      unless reachable?
        manual = GROUPS.map(&:manual).join(", and ")
        return Report.todo("Your terminal needs Full Disk Access to change Safari's settings; #{manual}")
      end

      changed = GROUPS.select { |group| apply_group(group) }
      Report.todo("Quit Safari (⌘Q) and reopen it so its new settings stick") if changed.any? && running?
    end

    private

    # True when it changed something.
    def apply_group(group)
      want = group.value ? "1" : "0"
      off = group.keys.reject { |key| @shell.capture("defaults", "read", DOMAIN, key).strip == want }
      return false if off.empty?

      written = off.all? { |key| @shell.run("defaults", "write", DOMAIN, key, "-bool", group.value.to_s, err: File::NULL) }
      unless written
        Report.failed("#{group.fail}; #{group.manual}")
        return false
      end

      puts "✅ #{group.done}"
      true
    end

    # Readable only with Full Disk Access (or before Safari has ever run).
    def reachable?
      @prefs.children if @prefs.exist?
      true
    rescue SystemCallError
      false
    end

    def running?
      @shell.capture("osascript", "-e", %(application id "#{DOMAIN}" is running)).strip == "true"
    end
  end

  # Mimestream uses Gmail's keyboard shortcuts. Mimestream is sandboxed, so
  # it keeps its settings in its container, which a terminal can reach only
  # with Full Disk Access.
  class MimestreamShortcuts
    DOMAIN = "com.mimestream.Mimestream"
    KEY = "KeyboardShortcutSet"
    MANUAL = "pick Gmail's keyboard shortcuts in Mimestream's Settings"

    def initialize(home_dir:, host: RbConfig::CONFIG["host"], shell: Shell.new)
      @prefs = Pathname(home_dir).join("Library", "Containers", DOMAIN, "Data", "Library", "Preferences")
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os
      return Report.todo("Your terminal needs Full Disk Access to set Mimestream's shortcuts; #{MANUAL}") unless reachable?
      return if @shell.capture("defaults", "read", DOMAIN, KEY).strip == "gmail"

      unless @shell.run("defaults", "write", DOMAIN, KEY, "-string", "gmail", err: File::NULL)
        return Report.failed("Couldn't set Mimestream's keyboard shortcuts; #{MANUAL}")
      end

      puts "✅ Mimestream uses Gmail's keyboard shortcuts"
      Report.todo("Quit Mimestream (⌘Q) and reopen it to use Gmail's shortcuts") if running?
    end

    private

    # Readable only with Full Disk Access (or before Mimestream has ever run).
    def reachable?
      @prefs.children if @prefs.exist?
      true
    rescue SystemCallError
      false
    end

    def running?
      @shell.capture("osascript", "-e", %(application id "#{DOMAIN}" is running)).strip == "true"
    end
  end

  # ~/.ssh/config stays local and unmanaged, for private hosts. This only makes
  # sure it pulls in the shared common_config. SSH uses the first value it finds
  # for each setting, so the Include belongs below host-specific entries: never
  # move it, and append it (not prepend it) when it's missing.
  class SshConfig
    INCLUDE = "Include common_config"
    INCLUDE_PATTERN = /^\s*Include\s+common_config\s*$/i
    MATCH_ALL = "Match all"
    BLOCK_PATTERN = /^\s*(Host|Match)\s/i
    EVERY_HOST_PATTERN = /^\s*(Host\s+\*|Match\s+all)\s*$/i
    MATCH_ALL_NOTE = "# Ends any Host block above, so common_config applies to every host."
    TAIL = "#{MATCH_ALL_NOTE}\n#{MATCH_ALL}\n#{INCLUDE}\n"
    TEMPLATE = <<~CONFIG + TAIL
      # Put host-specific entries above the Include below.
      # SSH uses the first value it finds for each setting, so anything here
      # wins over the shared defaults in common_config. For example:
      #
      # Host nas
      #   HostName nas.example.ts.net
      #   Port 8022
      #   PasswordAuthentication yes
      #   PubkeyAuthentication no

    CONFIG
    GITHUB_KEY = "github_id.pub"
    OLD_GITHUB_KEY = "github_id_ed25519.pub"

    def initialize(home_dir:)
      @ssh_dir = Pathname(home_dir).join(".ssh")
      @config = @ssh_dir.join("config")
    end

    def ensure_include
      @ssh_dir.mkpath
      @ssh_dir.chmod(0o700)

      unless @config.exist?
        @config.write(TEMPLATE)
        @config.chmod(0o600)
        return
      end

      contents = @config.read
      if contents.match?(INCLUDE_PATTERN)
        free_include(contents)
      else
        separator = contents.end_with?("\n") ? "\n" : "\n\n"
        @config.write("#{contents}#{separator}#{TAIL}")
      end
    end

    # common_config looks for the GitHub key at a name that doesn't say its
    # type, so a new key of any type can replace it. Move the old file there.
    def rename_github_key
      old_key = @ssh_dir.join(OLD_GITHUB_KEY)
      return unless old_key.exist?

      key = @ssh_dir.join(GITHUB_KEY)
      key.exist? ? old_key.delete : old_key.rename(key)
    end

    private

    # An Include under a Host or Match block applies only to those hosts.
    # Put Match all just above it to end that block; never move the Include.
    def free_include(contents)
      lines = contents.lines
      at = lines.index { |line| line.match?(INCLUDE_PATTERN) }
      block = lines[0...at].reverse.find { |line| line.match?(BLOCK_PATTERN) }
      return if block.nil? || block.match?(EVERY_HOST_PATTERN)

      lines.insert(at, "#{MATCH_ALL_NOTE}\n", "#{MATCH_ALL}\n")
      @config.write(lines.join)
    end
  end

  # Asks Chrome to offer extensions from the Chrome Web Store. Chrome adds each
  # one on its next launch and asks you to turn it on.
  # See https://developer.chrome.com/docs/extensions/how-to/distribute/install-extensions
  class ChromeExtensions
    EXTENSIONS = {
      "aeblfdkhhhdcdjpifhhbdiojplfjncoa" => "1Password"
    }.freeze
    WEB_STORE = JSON.generate(external_update_url: "https://clients2.google.com/service/update2/crx")

    def initialize(home_dir:, host: RbConfig::CONFIG["host"])
      @chrome = Pathname(home_dir).join("Library", "Application Support", "Google", "Chrome")
      @dir = @chrome.join("External Extensions")
      @mac_os = String(host).downcase.include?("darwin")
    end

    def apply
      return unless @mac_os

      EXTENSIONS.each do |id, name|
        file = @dir.join("#{id}.json")
        next if file.exist? && file.read == WEB_STORE
        next if installed?(id)

        offer(file, id, name)
      end
    end

    private

    def offer(file, id, name)
      @dir.mkpath
      file.write(WEB_STORE)
    rescue SystemCallError => e
      # Newer macOS keeps a terminal without Full Disk Access out of other
      # apps' folders. bootstrap.sh opens the Web Store page instead.
      reason = e.class.name.split("::").last
      if installed?(id).nil?
        puts "ℹ️  Couldn't check Chrome for #{name} (#{reason}); if it's missing, add it from the Chrome Web Store"
      else
        Report.todo("Couldn't ask Chrome to offer #{name} (#{reason}); add it from the Chrome Web Store")
      end
    end

    # In any Chrome profile; nil when macOS won't let us look.
    def installed?(id)
      return false unless @chrome.exist?

      @chrome.children.any? { |profile| profile.join("Extensions", id).directory? }
    rescue SystemCallError
      nil
    end
  end

  # Makes 1Password the AutoFill provider for passwords and passkeys, the
  # checkbox under System Settings → General → AutoFill & Passwords. Turning
  # off Apple's own Passwords there is manual; bootstrap.sh opens that pane.
  class OnePasswordAutoFill
    EXTENSION = "com.1password.1password.autofill-extension"

    def initialize(host: RbConfig::CONFIG["host"], shell: Shell.new)
      @mac_os = String(host).downcase.include?("darwin")
      @shell = shell
    end

    def apply
      return unless @mac_os

      status = @shell.capture("pluginkit", "-m", "-A", "-i", EXTENSION)
      return if status.strip.empty? # 1Password isn't installed.
      return if status.lstrip.start_with?("+") # Already on.

      @shell.run("pluginkit", "-e", "use", "-i", EXTENSION)
    end
  end

  class GitSigning
    OP_SSH_SIGN_PATHS = [
      "/Applications/1Password.app/Contents/MacOS/op-ssh-sign",
      "/opt/1Password/op-ssh-sign"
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
        Report.todo("op-ssh-sign not found, so git commits won't be signed; install 1Password, then run rake install again")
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
        Report.todo("claude or op not found, so the Claude Code GitHub MCP server isn't set up; install them, then run rake install again")
        return
      end

      config = {type: "http", url: SERVER_URL, headersHelper: helper.to_s}

      claude("mcp", "remove", "-s", "user", SERVER_NAME, err: File::NULL)
      if claude("mcp", "add-json", "-s", "user", SERVER_NAME, JSON.generate(config))
        puts "✅ Claude Code GitHub MCP gets its token from 1Password (#{helper})"
      else
        Report.failed("Could not register the Claude Code GitHub MCP server")
      end

      claude("plugin", "disable", "-s", "user", PLUGIN, err: File::NULL)
    end

    private

    attr_reader :helper

    # Stdin is /dev/null: under bootstrap it's /dev/tty, which Claude Code
    # can't watch (it crashes with "EINVAL: invalid argument, kqueue").
    def claude(*args, **options)
      system("claude", *args, in: File::NULL, out: File::NULL, **options)
    end

    def installed?(binary)
      system("which #{binary} > /dev/null 2>&1")
    end
  end
end
