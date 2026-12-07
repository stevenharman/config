require_relative "test_helper"

class MimestreamShortcutsTest < Minitest::Test
  DOMAIN = "com.mimestream.Mimestream"
  READ = ["defaults", "read", DOMAIN, "KeyboardShortcutSet"].freeze
  WRITE = ["defaults", "write", DOMAIN, "KeyboardShortcutSet", "-string", "gmail"].freeze
  RUNNING = ["osascript", "-e", %(application id "#{DOMAIN}" is running)].freeze

  def setup
    Setup::Report.reset
    @home = Pathname(Dir.mktmpdir)
    @prefs = @home.join("Library/Containers/#{DOMAIN}/Data/Library/Preferences")
    @prefs.mkpath
  end

  def teardown
    @prefs.chmod(0o700) if @prefs.exist?
    @home.rmtree
  end

  def test_switches_to_gmail_shortcuts
    shell = FakeShell.new.stub(READ, output: "default\n")

    out = apply(shell)

    assert shell.ran?(*WRITE)
    assert_includes out, "Gmail"
    assert_empty Setup::Report.items
  end

  def test_leaves_gmail_shortcuts_alone
    shell = FakeShell.new.stub(READ, output: "gmail\n")

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_empty out
  end

  # Before Mimestream first runs there's no container; defaults writes to
  # ~/Library/Preferences, and macOS moves that in on first launch.
  def test_writes_before_mimestream_has_ever_run
    @prefs.rmtree
    shell = FakeShell.new.stub(READ, output: "")

    apply(shell)

    assert shell.ran?(*WRITE)
  end

  # A terminal without Full Disk Access can't reach the container; `defaults
  # write` would fail with "Could not write domain".
  def test_asks_you_to_do_it_without_full_disk_access
    @prefs.chmod(0o000)
    shell = FakeShell.new.stub(READ, output: "")

    apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_match(/Full Disk Access/, report)
  end

  def test_reports_a_failed_write
    shell = FakeShell.new.stub(READ, output: "default\n").stub(WRITE, result: false)

    apply(shell)

    assert_match(/❌.*Mimestream/, report)
  end

  def test_reminds_you_to_restart_mimestream_when_it_is_open
    shell = FakeShell.new.stub(READ, output: "default\n").stub(RUNNING, output: "true\n")

    apply(shell)

    assert_match(/Quit Mimestream/, report)
  end

  private

  def report = Setup::Report.items.map(&:first).join("\n")

  def apply(shell)
    out, _err = capture_io { Setup::MimestreamShortcuts.new(home_dir: @home, host: "arm64-apple-darwin27", shell: shell).apply }
    out
  end
end
