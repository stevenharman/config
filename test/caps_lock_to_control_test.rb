require_relative "test_helper"

class CapsLockToControlTest < Minitest::Test
  LABEL = "com.stevenharman.capslock-to-control"
  KEY = "com.apple.keyboard.modifiermapping.1452-834-0"
  LIST = ["hidutil", "list", "--matching", '{"Built-In":1,"PrimaryUsagePage":1,"PrimaryUsage":6}'].freeze
  BUILT_IN = <<~OUT
    Services:
    VendorID ProductID LocationID UsagePage Usage RegistryID  Transport Class                         Product                            UserClass Built-In
    0x5ac    0x342     0x33       1         6     0x100000c03 SPI       AppleHIDKeyboardEventDriverV2 Apple Internal Keyboard / Trackpad (null)    1

    Devices:
  OUT
  SET = <<~OUT
    (
            {
            HIDKeyboardModifierMappingDst = 30064771300;
            HIDKeyboardModifierMappingSrc = 30064771129;
        }
    )
  OUT

  def setup
    @home = Pathname(Dir.mktmpdir)
    @plist = @home.join("Library/LaunchAgents/#{LABEL}.plist")
  end

  def teardown
    @home.rmtree
  end

  def test_sets_modifier_keys_for_the_built_in_keyboard
    shell = FakeShell.new.stub(LIST, output: BUILT_IN)

    out = apply(shell)

    write = shell.commands.find { |c| c.first(4) == ["defaults", "-currentHost", "write", "-g"] }
    assert_equal KEY, write&.at(4)
    assert_equal "-array", write[5]
    assert_includes write[6], "<key>HIDKeyboardModifierMappingSrc</key><integer>30064771129</integer>"
    assert_includes write[6], "<key>HIDKeyboardModifierMappingDst</key><integer>30064771300</integer>"
    assert_includes out, "Caps Lock"
  end

  def test_applies_the_mapping_now_without_waiting_for_login
    shell = FakeShell.new.stub(LIST, output: BUILT_IN)

    apply(shell)

    assert shell.ran?("hidutil", "property", "--matching", '{"VendorID":1452,"ProductID":834}', "--set",
      '{"UserKeyMapping":[{"HIDKeyboardModifierMappingSrc":30064771129,"HIDKeyboardModifierMappingDst":30064771300}]}')
  end

  def test_leaves_it_alone_when_already_set
    shell = FakeShell.new.stub(LIST, output: BUILT_IN).stub(["defaults", "-currentHost", "read", "-g", KEY], output: SET)

    apply(shell)

    refute shell.ran_prefix?("defaults", "-currentHost", "write")
    refute shell.ran_prefix?("hidutil", "property")
  end

  def test_points_to_settings_when_there_is_no_built_in_keyboard
    shell = FakeShell.new.stub(LIST, output: "Services:\n\nDevices:\n")

    out = apply(shell)

    refute shell.ran_prefix?("defaults", "-currentHost", "write")
    assert_includes out, "Modifier Keys"
  end

  def test_removes_the_old_login_item
    @plist.dirname.mkpath
    @plist.write("<plist/>")
    shell = FakeShell.new.stub(LIST, output: BUILT_IN)

    apply(shell)

    refute @plist.exist?
    assert shell.ran?("launchctl", "bootout", "gui/#{Process.uid}/#{LABEL}")
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::CapsLockToControl.new(host: "x86_64-pc-linux-gnu", home_dir: @home, shell: shell).apply

    assert_empty shell.commands
  end

  private

  def apply(shell)
    out, _ = capture_io do
      Setup::CapsLockToControl.new(host: "arm64-apple-darwin27", home_dir: @home, shell: shell).apply
    end
    out
  end
end
