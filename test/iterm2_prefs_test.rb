require_relative "test_helper"

class ITerm2PrefsTest < Minitest::Test
  DOMAIN = "com.googlecode.iterm2"

  def setup
    @home = Pathname(Dir.mktmpdir)
    @folder = @home.join("Library/CloudStorage/Dropbox-Personal/iTerm2")
  end

  def teardown
    @home.rmtree
  end

  def test_points_iterm2_at_the_dropbox_folder
    @folder.mkpath
    shell = FakeShell.new

    out = apply(shell)

    assert shell.ran?("defaults", "write", DOMAIN, "PrefsCustomFolder", "-string", @folder.to_s)
    assert shell.ran?("defaults", "write", DOMAIN, "LoadPrefsFromCustomFolder", "-bool", "true")
    assert shell.ran?("defaults", "write", DOMAIN, "NoSyncNeverRemindPrefsChangesLostForFile", "-bool", "true")
    assert shell.ran?("defaults", "write", DOMAIN, "NoSyncNeverRemindPrefsChangesLostForFile_selection", "-int", "2")
    assert_includes out, "iTerm2"
  end

  def test_leaves_it_alone_when_already_set
    @folder.mkpath
    shell = already_set(FakeShell.new)

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_empty out
  end

  def test_waits_for_dropbox_when_the_folder_is_missing
    shell = FakeShell.new

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_includes out, "Dropbox"
    assert Setup::Report.items.any? { |line, _| line.include?("Dropbox") }, "the Dropbox reminder isn't in the summary"
  end

  def test_waits_when_iterm2_is_running
    @folder.mkpath
    shell = FakeShell.new.stub(["osascript", "-e", %(application id "#{DOMAIN}" is running)], output: "true\n")

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    assert_includes out, "Quit iTerm2"
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::ITerm2Prefs.new(home_dir: @home, host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def already_set(shell)
    shell
      .stub(["defaults", "read", DOMAIN, "PrefsCustomFolder"], output: "#{@folder}\n")
      .stub(["defaults", "read", DOMAIN, "LoadPrefsFromCustomFolder"], output: "1\n")
      .stub(["defaults", "read", DOMAIN, "NoSyncNeverRemindPrefsChangesLostForFile"], output: "1\n")
      .stub(["defaults", "read", DOMAIN, "NoSyncNeverRemindPrefsChangesLostForFile_selection"], output: "2\n")
  end

  def apply(shell)
    out, _ = capture_io do
      Setup::ITerm2Prefs.new(home_dir: @home, host: "arm64-apple-darwin27", shell: shell).apply
    end
    out
  end
end
