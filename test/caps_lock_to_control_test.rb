require_relative "test_helper"

class CapsLockToControlTest < Minitest::Test
  MAPPING = '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771296}]}'
  LABEL = "com.stevenharman.capslock-to-control"

  def setup
    @home = Pathname(Dir.mktmpdir)
    @plist = @home.join("Library/LaunchAgents/#{LABEL}.plist")
  end

  def teardown
    @home.rmtree
  end

  def test_installs_launch_agent_that_reapplies_mapping_at_login
    shell = FakeShell.new

    apply(shell)

    xml = @plist.read
    assert_includes xml, "<string>#{LABEL}</string>"
    assert_includes xml, "<string>/usr/bin/hidutil</string>"
    assert_includes xml, "<string>#{MAPPING}</string>"
    assert_match %r{<key>RunAtLoad</key>\s*<true/>}, xml
    assert shell.ran_prefix?("launchctl", "bootstrap")
  end

  def test_applies_mapping_now_on_every_run
    shell = FakeShell.new

    apply(shell)
    apply(shell)

    assert_equal 2, shell.commands.count { |c| c == ["/usr/bin/hidutil", "property", "--set", MAPPING] }
  end

  def test_second_run_leaves_launch_agent_alone
    apply(FakeShell.new)
    before = @plist.mtime
    shell = FakeShell.new

    apply(shell)

    assert_equal before, @plist.mtime
    refute shell.ran_prefix?("launchctl")
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::CapsLockToControl.new(host: "x86_64-pc-linux-gnu", home_dir: @home, shell: shell).apply

    assert_empty shell.commands
    refute @plist.exist?
  end

  private

  def apply(shell)
    Setup::CapsLockToControl.new(host: "arm64-apple-darwin27", home_dir: @home, shell: shell).apply
  end
end
