require_relative "test_helper"

class MacOSDefaultsTest < Minitest::Test
  MAC = "arm64-apple-darwin27"
  DOCK_AS_WANTED = {"autohide" => "1", "tilesize" => "48", "magnification" => "1", "largesize" => "128", "show-recents" => "0"}.freeze

  def test_changes_nothing_when_everything_already_matches
    shell = shell_reading(DOCK_AS_WANTED)

    apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    refute shell.ran_prefix?("killall")
    refute shell.ran_prefix?("osascript")
  end

  def test_writes_only_the_setting_that_differs_and_restarts_dock
    shell = shell_reading(DOCK_AS_WANTED.merge("tilesize" => "36"))

    apply(shell)

    writes = shell.commands.select { |c| c.first(2) == ["defaults", "write"] }
    assert_equal [["defaults", "write", "com.apple.dock", "tilesize", "-int", "48"]], writes
    assert_equal 1, shell.commands.count { |c| c == ["killall", "Dock"] }
  end

  def test_restarts_dock_once_for_several_changes
    shell = shell_reading(DOCK_AS_WANTED.merge("autohide" => "0", "largesize" => "64"))

    apply(shell)

    assert shell.ran?("defaults", "write", "com.apple.dock", "autohide", "-bool", "true")
    assert shell.ran?("defaults", "write", "com.apple.dock", "largesize", "-int", "128")
    assert_equal 1, shell.commands.count { |c| c == ["killall", "Dock"] }
  end

  def test_treats_a_missing_setting_as_different
    shell = shell_reading(DOCK_AS_WANTED.except("magnification"))

    apply(shell)

    assert shell.ran?("defaults", "write", "com.apple.dock", "magnification", "-bool", "true")
  end

  def test_turns_on_keyboard_navigation_without_restarting_anything
    shell = shell_reading(DOCK_AS_WANTED, keyboard_ui_mode: "0")

    apply(shell)

    assert shell.ran?("defaults", "write", "NSGlobalDomain", "AppleKeyboardUIMode", "-int", "2")
    refute shell.ran_prefix?("killall")
  end

  def test_turns_on_dark_mode_when_light
    shell = shell_reading(DOCK_AS_WANTED, interface_style: "")

    apply(shell)

    assert shell.ran_prefix?("osascript")
  end

  def test_leaves_dark_mode_alone_when_already_dark
    shell = shell_reading(DOCK_AS_WANTED)

    apply(shell)

    refute shell.ran_prefix?("osascript")
    refute shell.ran_prefix?("defaults", "delete")
  end

  # Auto reads as Dark at night, but turns light by day.
  def test_turns_off_auto_appearance_even_when_dark_for_now
    shell = shell_reading(DOCK_AS_WANTED, auto_appearance: true)

    apply(shell)

    assert shell.ran?("defaults", "delete", "-g", "AppleInterfaceStyleSwitchesAutomatically")
    assert shell.ran_prefix?("osascript")
  end

  def test_does_nothing_on_linux
    shell = FakeShell.new

    Setup::MacOSDefaults.new(host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def apply(shell)
    Setup::MacOSDefaults.new(host: MAC, shell: shell).apply
  end

  def shell_reading(dock, interface_style: "Dark", keyboard_ui_mode: "2", auto_appearance: false)
    shell = FakeShell.new
    shell.stub(["defaults", "read", "com.apple.dock"], result: false, output: "")
    dock.each { |key, value| shell.stub(["defaults", "read", "com.apple.dock", key], output: "#{value}\n") }
    shell.stub(["defaults", "read", "NSGlobalDomain", "AppleKeyboardUIMode"], output: "#{keyboard_ui_mode}\n")
    shell.stub(["defaults", "read", "-g", "AppleInterfaceStyle"], output: interface_style.empty? ? "" : "#{interface_style}\n")
    shell.stub(["defaults", "read", "-g", "AppleInterfaceStyleSwitchesAutomatically"], output: auto_appearance ? "1\n" : "")
  end
end
