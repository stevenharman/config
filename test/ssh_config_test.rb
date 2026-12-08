require_relative "test_helper"

class SshConfigTest < Minitest::Test
  def setup
    @home = Pathname(Dir.mktmpdir)
    @config = @home.join(".ssh/config")
  end

  def teardown
    @home.rmtree
  end

  def test_creates_private_config_from_template_when_missing
    ensure_include

    assert_equal 0o700, @home.join(".ssh").stat.mode & 0o777
    assert_equal 0o600, @config.stat.mode & 0o777
    assert_equal Setup::SshConfig::TEMPLATE, @config.read
  end

  def test_template_shows_a_masked_example_and_ends_with_match_all_and_the_include
    lines = Setup::SshConfig::TEMPLATE.lines.map(&:chomp)

    assert_equal ["# Ends any Host block above, so common_config applies to every host.", "Match all", "Include common_config"], lines.last(3)
    assert_includes lines, "#   HostName nas.example.ts.net"
    assert lines.grep(/HostName/).all? { |l| l.start_with?("#") }
  end

  def test_appends_include_to_existing_config_without_one
    original = "Host nas\n  Port 8022\n"
    write_config(original)

    ensure_include

    assert_equal "#{original}\n# Ends any Host block above, so common_config applies to every host.\nMatch all\nInclude common_config\n", @config.read
  end

  # An Include under a Host block applies only to that host. Match all ends
  # the block, so common_config applies everywhere; the Include stays put.
  def test_frees_an_include_stuck_inside_a_host_block
    write_config("Host nas\n  Port 8022\n\nInclude common_config\n\nHost *\n  AddKeysToAgent yes\n")

    ensure_include

    assert_equal "Host nas\n  Port 8022\n\n# Ends any Host block above, so common_config applies to every host.\nMatch all\nInclude common_config\n\nHost *\n  AddKeysToAgent yes\n", @config.read
  end

  def test_leaves_an_include_that_already_applies_everywhere
    [
      "# notes\nInclude common_config\n\nHost nas\n  Port 8022\n",
      "Host nas\n  Port 8022\n\nHost *\n  AddKeysToAgent yes\nInclude common_config\n",
      "Host nas\n  Port 8022\n\nMatch all\nInclude common_config\n"
    ].each do |original|
      write_config(original)

      ensure_include

      assert_equal original, @config.read
    end
  end

  def test_second_run_changes_nothing
    write_config("Host nas\n  Port 8022")
    ensure_include
    after_first = @config.read

    ensure_include

    assert_equal after_first, @config.read
  end

  # The GitHub key used to live at a name that said its type. Its name no
  # longer does, so a new key of any type can take its place.
  def test_renames_the_old_github_key_file
    old_key = write_key("github_id_ed25519.pub", "ssh-ed25519 AAAAold")

    rename_github_key

    refute old_key.exist?
    assert_equal "ssh-ed25519 AAAAold", @home.join(".ssh/github_id.pub").read
  end

  # bootstrap.sh writes the key from 1Password, so that copy wins.
  def test_drops_the_old_github_key_file_when_the_new_one_exists
    old_key = write_key("github_id_ed25519.pub", "ssh-ed25519 AAAAold")
    write_key("github_id.pub", "ssh-rsa AAAAnew")

    rename_github_key

    refute old_key.exist?
    assert_equal "ssh-rsa AAAAnew", @home.join(".ssh/github_id.pub").read
  end

  def test_leaves_things_alone_without_an_old_github_key_file
    rename_github_key

    refute @home.join(".ssh/github_id.pub").exist?
  end

  private

  def rename_github_key
    Setup::SshConfig.new(home_dir: @home).rename_github_key
  end

  def write_key(name, key)
    path = @home.join(".ssh", name)
    path.dirname.mkpath
    path.write(key)
    path
  end

  def ensure_include
    Setup::SshConfig.new(home_dir: @home).ensure_include
  end

  def write_config(text)
    @config.dirname.mkpath
    @config.write(text)
  end
end
