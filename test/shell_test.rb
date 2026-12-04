require_relative "test_helper"

class ShellTest < Minitest::Test
  def test_capture_returns_command_output
    assert_equal "hi\n", Setup::Shell.new.capture("echo", "hi")
  end

  def test_run_returns_false_for_failing_command
    refute Setup::Shell.new.run("false")
  end
end
