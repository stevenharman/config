require_relative "test_helper"

class TerminalCloseOnExitTest < Minitest::Test
  READ = Setup::TerminalCloseOnExit::READ
  WRITE = Setup::TerminalCloseOnExit::WRITE

  def setup
    Setup::Report.reset
  end

  def test_sets_the_default_profile_to_close_when_the_shell_exits
    shell = profile(FakeShell.new, "Basic")

    out = apply(shell)

    assert shell.ran?("bash", "-c", WRITE, "_", "Window Settings.Basic.shellExitAction")
    assert_includes out, "Terminal"
  end

  def test_reminds_you_to_restart_terminal_when_it_is_open
    shell = profile(FakeShell.new, "Basic")
      .stub(["osascript", "-e", 'application id "com.apple.Terminal" is running'], output: "true\n")

    apply(shell)

    assert shell.ran?("bash", "-c", WRITE, "_", "Window Settings.Basic.shellExitAction")
    assert Setup::Report.items.any? { |line, _| line.include?("Quit Terminal (⌘Q)") }
  end

  def test_no_reminder_when_terminal_is_closed
    shell = profile(FakeShell.new, "Basic")

    apply(shell)

    assert_empty Setup::Report.items
  end

  def test_uses_whichever_profile_is_the_default
    shell = profile(FakeShell.new, "Pro")

    apply(shell)

    assert shell.ran?("bash", "-c", WRITE, "_", "Window Settings.Pro.shellExitAction")
  end

  def test_leaves_it_alone_when_already_set
    shell = profile(FakeShell.new, "Basic").stub(read("Window Settings.Basic.shellExitAction"), output: "1\n")

    out = apply(shell)

    refute shell.ran_prefix?("bash", "-c", WRITE)
    assert_empty out
  end

  # Writing only this key would replace the whole profile and break it.
  def test_never_writes_a_profile_terminal_has_not_saved
    shell = FakeShell.new
      .stub(["defaults", "read", "com.apple.Terminal", "Default Window Settings"], output: "Basic\n")

    apply(shell)

    refute shell.ran_prefix?("bash", "-c", WRITE)
    assert Setup::Report.items.any? { |line, _| line.include?("Terminal") }
  end

  def test_reports_a_failed_write
    shell = profile(FakeShell.new, "Basic").stub(["bash", "-c", WRITE], result: false)

    apply(shell)

    assert Setup::Report.items.any? { |line, _| line.start_with?("❌") }
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::TerminalCloseOnExit.new(host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def read(path) = ["bash", "-c", READ, "_", path]

  def profile(shell, name)
    shell
      .stub(["defaults", "read", "com.apple.Terminal", "Default Window Settings"], output: "#{name}\n")
      .stub(read("Window Settings.#{name}.name"), output: "#{name}\n")
  end

  def apply(shell)
    out, _ = capture_io do
      Setup::TerminalCloseOnExit.new(host: "arm64-apple-darwin27", shell: shell).apply
    end
    out
  end
end
