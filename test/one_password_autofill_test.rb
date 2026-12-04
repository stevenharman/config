require_relative "test_helper"

class OnePasswordAutoFillTest < Minitest::Test
  ID = "com.1password.1password.autofill-extension"

  def test_turns_on_the_extension_when_it_is_off
    shell = FakeShell.new.stub(["pluginkit", "-m", "-A", "-i", ID], output: "     #{ID}(8.12.48)\n")

    apply(shell)

    assert shell.ran?("pluginkit", "-e", "use", "-i", ID)
  end

  def test_leaves_it_alone_when_already_on
    shell = FakeShell.new.stub(["pluginkit", "-m", "-A", "-i", ID], output: "+    #{ID}(8.12.48)\n")

    apply(shell)

    refute shell.ran_prefix?("pluginkit", "-e")
  end

  def test_skips_when_1password_is_not_installed
    shell = FakeShell.new.stub(["pluginkit", "-m", "-A", "-i", ID], output: "")

    apply(shell)

    refute shell.ran_prefix?("pluginkit", "-e")
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::OnePasswordAutoFill.new(host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def apply(shell)
    Setup::OnePasswordAutoFill.new(host: "arm64-apple-darwin27", shell: shell).apply
  end
end
