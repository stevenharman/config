require_relative "test_helper"

class TouchIdTest < Minitest::Test
  def test_runs_enable_script_on_mac
    shell = FakeShell.new

    Setup::TouchId.new(host: "arm64-apple-darwin27", working_dir: Pathname("/repo"), shell: shell).configure

    assert shell.ran?("/repo/bin/enable_sudo_touchid")
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::TouchId.new(host: "x86_64-pc-linux-gnu", working_dir: Pathname("/repo"), shell: shell).configure

    assert_empty shell.commands
  end
end
