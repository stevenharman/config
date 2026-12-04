require_relative "test_helper"

class OhMyZshTest < Minitest::Test
  URL = "https://github.com/ohmyzsh/ohmyzsh.git"

  def setup
    @home = Pathname(Dir.mktmpdir)
  end

  def teardown
    @home.rmtree
  end

  def test_clones_oh_my_zsh_when_missing
    shell = FakeShell.new

    capture_io { Setup::OhMyZsh.new(home_dir: @home, shell: shell).install }

    assert shell.ran?("git", "clone", "--depth=1", URL, @home.join(".oh-my-zsh").to_s)
  end

  def test_leaves_an_existing_install_alone
    @home.join(".oh-my-zsh").mkpath
    shell = FakeShell.new

    Setup::OhMyZsh.new(home_dir: @home, shell: shell).install

    assert_empty shell.commands
  end
end
