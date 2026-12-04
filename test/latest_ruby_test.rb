require_relative "test_helper"

class LatestRubyTest < Minitest::Test
  LIST = <<~OUT
    3.3.14
    3.4.13
    4.0.10
    jruby-10.1.3.0
    truffleruby-40.1.0
  OUT

  def setup
    Setup::Report.reset
  end

  def test_installs_the_latest_ruby_and_makes_it_global
    shell = rbenv(FakeShell.new, installed: "3.4.13\n", global: "3.4.13")

    out = apply(shell)

    assert shell.ran?("rbenv", "install", "4.0.10")
    assert shell.ran?("rbenv", "global", "4.0.10")
    assert_includes out, "4.0.10"
  end

  def test_makes_an_installed_latest_ruby_global
    shell = rbenv(FakeShell.new, installed: "3.4.13\n4.0.10\n", global: "3.4.13")

    apply(shell)

    refute shell.ran_prefix?("rbenv", "install", "4.0.10")
    assert shell.ran?("rbenv", "global", "4.0.10")
  end

  def test_leaves_it_alone_when_already_latest
    shell = rbenv(FakeShell.new, installed: "4.0.10\n", global: "4.0.10")

    out = apply(shell)

    refute shell.ran_prefix?("rbenv", "install", "4.0.10")
    refute shell.ran_prefix?("rbenv", "global", "4.0.10")
    assert_empty out
  end

  def test_upgrades_ruby_build_first_so_it_knows_the_latest_ruby
    shell = rbenv(FakeShell.new, installed: "4.0.10\n", global: "4.0.10")
      .stub(["brew", "outdated", "--quiet", "ruby-build"], output: "ruby-build\n")

    capture_io { apply(shell) }

    upgrade = shell.commands.index(["brew", "upgrade", "ruby-build"])
    list = shell.commands.index(["rbenv", "install", "--list"])
    assert upgrade && upgrade < list, "didn't upgrade ruby-build before listing Rubies"
  end

  def test_does_not_switch_when_the_install_fails
    shell = rbenv(FakeShell.new, installed: "3.4.13\n", global: "3.4.13")
      .stub(["rbenv", "install", "4.0.10"], result: false)

    capture_io { apply(shell) }

    refute shell.ran_prefix?("rbenv", "global", "4.0.10")
    assert Setup::Report.items.any? { |line, _| line.start_with?("❌") && line.include?("4.0.10") }
  end

  def test_skips_without_rbenv
    shell = FakeShell.new

    apply(shell)

    refute shell.ran_prefix?("rbenv")
  end

  private

  def rbenv(shell, installed:, global:)
    shell
      .stub(["which", "rbenv"], output: "/opt/homebrew/bin/rbenv\n")
      .stub(["which", "brew"], output: "/opt/homebrew/bin/brew\n")
      .stub(["rbenv", "install", "--list"], output: LIST)
      .stub(["rbenv", "versions", "--bare"], output: installed)
      .stub(["rbenv", "global"], output: "#{global}\n")
  end

  def apply(shell)
    out, _ = capture_io { Setup::LatestRuby.new(shell: shell).apply }
    out
  end
end
