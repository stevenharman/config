require_relative "test_helper"

class SafariSettingsTest < Minitest::Test
  AUTOFILL = %w[AutoFillPasswords AutoFillCreditCardData AutoFillFromAddressBook AutoFillMiscellaneousForms].freeze
  DEV_TOOLS = %w[
    IncludeDevelopMenu
    WebKitDeveloperExtrasEnabledPreferenceKey
    com.apple.Safari.ContentPageGroupIdentifier.WebKit2DeveloperExtrasEnabled
  ].freeze
  RUNNING = ["osascript", "-e", 'application id "com.apple.Safari" is running'].freeze

  def setup
    Setup::Report.reset
    @home = Pathname(Dir.mktmpdir)
    @prefs = @home.join("Library/Containers/com.apple.Safari/Data/Library/Preferences")
    @prefs.mkpath
  end

  def teardown
    @prefs.chmod(0o700) if @prefs.exist?
    @home.rmtree
  end

  def test_turns_off_autofill_that_is_on
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1")

    out = apply(shell)

    assert shell.ran?("defaults", "write", "com.apple.Safari", "AutoFillPasswords", "-bool", "false")
    refute shell.ran_prefix?("defaults", "write", "com.apple.Safari", "AutoFillCreditCardData")
    assert_includes out, "AutoFill"
    refute_includes out, "developer"
  end

  def test_turns_on_dev_tools_that_are_off
    shell = safari(FakeShell.new, "IncludeDevelopMenu" => "0")

    out = apply(shell)

    assert shell.ran?("defaults", "write", "com.apple.Safari", "IncludeDevelopMenu", "-bool", "true")
    refute shell.ran_prefix?("defaults", "write", "com.apple.Safari", "WebKitDeveloperExtrasEnabledPreferenceKey")
    assert_includes out, "developer"
    refute_includes out, "AutoFill"
  end

  # `defaults read` prints nothing for a key Safari has never written.
  def test_turns_on_dev_tools_never_set
    shell = FakeShell.new
    AUTOFILL.each { |key| shell.stub(["defaults", "read", "com.apple.Safari", key], output: "0\n") }

    apply(shell)

    DEV_TOOLS.each do |key|
      assert shell.ran?("defaults", "write", "com.apple.Safari", key, "-bool", "true")
    end
  end

  def test_leaves_it_alone_when_already_set
    shell = safari(FakeShell.new)

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_empty out
  end

  def test_reminds_you_to_restart_safari_when_it_is_open
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1").stub(RUNNING, output: "true\n")

    apply(shell)

    assert Setup::Report.items.any? { |line, _| line.include?("Quit Safari") }
  end

  # Without Full Disk Access, macOS keeps the terminal out of Safari's settings.
  def test_points_to_safari_settings_without_full_disk_access
    @prefs.chmod(0o000)
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1")

    apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert Setup::Report.items.any? { |line, _|
      line.include?("Full Disk Access") && line.include?("AutoFill") && line.include?("web developers")
    }
  end

  def test_reports_a_failed_write
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1")
      .stub(["defaults", "write", "com.apple.Safari"], result: false)

    apply(shell)

    assert Setup::Report.items.any? { |line, _| line.include?("Safari") }
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::SafariSettings.new(home_dir: @home, host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  # Starts from the desired state: AutoFill off, dev tools on.
  def safari(shell, overrides = {})
    AUTOFILL.each do |key|
      shell.stub(["defaults", "read", "com.apple.Safari", key], output: "#{overrides.fetch(key, "0")}\n")
    end
    DEV_TOOLS.each do |key|
      shell.stub(["defaults", "read", "com.apple.Safari", key], output: "#{overrides.fetch(key, "1")}\n")
    end
    shell
  end

  def apply(shell)
    out, _ = capture_io do
      Setup::SafariSettings.new(home_dir: @home, host: "arm64-apple-darwin27", shell: shell).apply
    end
    out
  end
end
