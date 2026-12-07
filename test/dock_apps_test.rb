require_relative "test_helper"

class DockAppsTest < Minitest::Test
  MAC = "arm64-apple-darwin27"
  SETTINGS = "/System/Applications/System Settings.app"
  MIRRORING = "/System/Applications/iPhone Mirroring.app"
  WANTED_READ = <<~PLIST
    (
            {
            "tile-data" =         {
                "file-data" =             {
                    "_CFURLString" = "file:///System/Applications/System%20Settings.app/";
                    "_CFURLStringType" = 15;
                };
                "file-label" = "System Settings";
            };
            "tile-type" = "file-tile";
        },
            {
            "tile-data" =         {
                "file-data" =             {
                    "_CFURLString" = "file:///System/Applications/iPhone%20Mirroring.app/";
                    "_CFURLStringType" = 15;
                };
            };
        }
    )
  PLIST

  def test_changes_nothing_when_only_the_wanted_apps_are_pinned
    shell = shell_reading(WANTED_READ)

    apply(shell)

    refute shell.ran_prefix?("defaults", "write")
    refute shell.ran_prefix?("killall")
  end

  def test_unpins_everything_else_and_restarts_the_dock
    extra = WANTED_READ.sub("(", '( { "tile-data" = { "file-data" = { "_CFURLString" = "file:///System/Applications/Safari.app/"; }; }; },')
    shell = shell_reading(extra)

    apply(shell)

    write = shell.commands.find { |c| c.first(4) == ["defaults", "write", "com.apple.dock", "persistent-apps"] }
    assert_equal "-array", write[4]
    assert_equal 2, write.size - 5
    assert_includes write[5], "<string>file:///System/Applications/System%20Settings.app/</string>"
    assert_includes write[6], "<string>file:///System/Applications/iPhone%20Mirroring.app/</string>"
    assert_includes write[5], "<string>file-tile</string>"
    assert shell.ran?("killall", "Dock")
  end

  def test_pins_the_wanted_apps_on_an_empty_dock
    shell = shell_reading("(\n)")

    apply(shell)

    assert shell.ran_prefix?("defaults", "write", "com.apple.dock", "persistent-apps", "-array")
  end

  # iPhone Mirroring needs Apple silicon and macOS 15; skip apps a Mac doesn't have.
  def test_leaves_out_apps_this_mac_does_not_have
    shell = shell_reading(WANTED_READ)

    apply(shell, exists: ->(path) { path == SETTINGS })

    write = shell.commands.find { |c| c.first(4) == ["defaults", "write", "com.apple.dock", "persistent-apps"] }
    assert_equal 1, write.size - 5
    assert_includes write[5], "System%20Settings.app"
  end

  def test_does_nothing_off_a_mac
    shell = shell_reading("(\n)")

    Setup::DockApps.new(host: "x86_64-linux", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def apply(shell, exists: ->(_path) { true })
    Setup::DockApps.new(host: MAC, shell: shell, exists: exists).apply
  end

  def shell_reading(persistent_apps)
    FakeShell.new.stub(["defaults", "read", "com.apple.dock", "persistent-apps"], output: persistent_apps)
  end
end
