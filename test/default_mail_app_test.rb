require_relative "test_helper"

class DefaultMailAppTest < Minitest::Test
  MAC = "arm64-apple-darwin27"
  MIMESTREAM = "com.mimestream.Mimestream"

  def test_makes_mimestream_the_default_email_app
    shell = shell_reading("com.apple.mail\n")

    apply(shell)

    assert(shell.commands.any? { |c| c.first == "osascript" && c.last.include?("LSSetDefaultHandlerForURLScheme") && c.last.include?(MIMESTREAM) })
  end

  def test_changes_nothing_when_mimestream_is_already_the_default
    shell = shell_reading("#{MIMESTREAM}\n")

    apply(shell)

    refute(shell.commands.any? { |c| c.last.include?("LSSetDefaultHandlerForURLScheme") })
  end

  # Launch Services keeps the lowercase ID it was given, so compare without case.
  def test_matches_the_app_id_without_regard_to_case
    shell = shell_reading("com.mimestream.mimestream\n")

    apply(shell)

    refute(shell.commands.any? { |c| c.last.include?("LSSetDefaultHandlerForURLScheme") })
  end

  def test_leaves_the_default_alone_when_mimestream_is_missing
    shell = shell_reading("com.apple.mail\n")

    apply(shell, installed: false)

    assert_empty shell.commands
  end

  def test_does_nothing_off_a_mac
    shell = shell_reading("com.apple.mail\n")

    Setup::DefaultMailApp.new(host: "x86_64-linux", shell: shell, installed: -> { true }).apply

    assert_empty shell.commands
  end

  private

  def apply(shell, installed: true)
    Setup::DefaultMailApp.new(host: MAC, shell: shell, installed: -> { installed }).apply
  end

  # Reading runs LSCopyDefaultHandlerForURLScheme; setting runs LSSetDefaultHandlerForURLScheme.
  def shell_reading(handler)
    FakeShell.new.stub(["osascript", "-l", "JavaScript", "-e", Setup::DefaultMailApp::READ], output: handler)
  end
end
