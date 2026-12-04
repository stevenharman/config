require_relative "test_helper"

class SafariAutoFillTest < Minitest::Test
  KEYS = %w[AutoFillPasswords AutoFillCreditCardData AutoFillFromAddressBook AutoFillMiscellaneousForms].freeze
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

  def test_turns_off_what_is_on
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1")

    out = apply(shell)

    assert shell.ran?("defaults", "write", "com.apple.Safari", "AutoFillPasswords", "-bool", "false")
    refute shell.ran_prefix?("defaults", "write", "com.apple.Safari", "AutoFillCreditCardData")
    assert_includes out, "Safari"
  end

  def test_leaves_it_alone_when_all_off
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
    assert Setup::Report.items.any? { |line, _| line.include?("Full Disk Access") && line.include?("Safari") }
  end

  def test_reports_a_failed_write
    shell = safari(FakeShell.new, "AutoFillPasswords" => "1")
      .stub(["defaults", "write", "com.apple.Safari"], result: false)

    apply(shell)

    assert Setup::Report.items.any? { |line, _| line.include?("Safari") }
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::SafariAutoFill.new(home_dir: @home, host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def safari(shell, on = {})
    KEYS.each do |key|
      shell.stub(["defaults", "read", "com.apple.Safari", key], output: "#{on.fetch(key, "0")}\n")
    end
    shell
  end

  def apply(shell)
    out, _ = capture_io do
      Setup::SafariAutoFill.new(home_dir: @home, host: "arm64-apple-darwin27", shell: shell).apply
    end
    out
  end
end
