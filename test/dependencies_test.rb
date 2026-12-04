require_relative "test_helper"

class DependenciesTest < Minitest::Test
  WORKING_DIR = Pathname("/repo")

  def test_mac_runs_brew_bundle_without_upgrades_when_brew_present
    shell = FakeShell.new.stub(["which", "brew"], output: "/opt/homebrew/bin/brew\n")

    install(host: "arm64-apple-darwin27", shell: shell)

    assert shell.ran?("brew", "bundle", "--no-upgrade", "--file", "/repo/Brewfile")
  end

  def test_mac_installs_claude_code_natively_when_missing
    shell = FakeShell.new
      .stub(["which", "brew"], output: "/opt/homebrew/bin/brew\n")
      .stub(["which", "claude"], output: "")

    install(host: "arm64-apple-darwin27", shell: shell)

    assert shell.ran?("bash", "-c", "curl -fsSL https://claude.ai/install.sh | bash")
  end

  def test_mac_leaves_existing_claude_code_alone
    shell = FakeShell.new.stub(["which"], output: "/somewhere/bin/thing\n")

    capture_io { install(host: "arm64-apple-darwin27", shell: shell) }

    refute shell.ran?("bash", "-c", "curl -fsSL https://claude.ai/install.sh | bash")
  end

  def test_mac_skips_bundle_when_brew_missing
    shell = FakeShell.new.stub(["which", "brew"], output: "")

    out, _ = capture_io { install(host: "arm64-apple-darwin27", shell: shell) }

    refute shell.ran_prefix?("brew")
    assert_match(/bootstrap\.sh/, out)
  end

  def test_linux_never_runs_brew_bundle
    shell = FakeShell.new.stub(["which"], output: "/usr/bin/something\n")

    capture_io { install(host: "x86_64-pc-linux-gnu", shell: shell) }

    refute shell.ran_prefix?("brew")
  end

  private

  def install(host:, shell:)
    Setup::Dependencies.new(host: host, shell: shell, working_dir: WORKING_DIR).install
  end
end
