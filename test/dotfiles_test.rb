require_relative "test_helper"

class DotfilesTest < Minitest::Test
  class ExplodingInput
    def gets = raise("prompted for input")
  end

  def setup
    @root = Pathname(Dir.mktmpdir)
    @home = @root.join("home").tap(&:mkpath)
    @working = @root.join("working").tap(&:mkpath)
    @working.join(".vimrc").write("set nocompatible\n")
    @original_stdin = $stdin
  end

  def teardown
    $stdin = @original_stdin
    @root.rmtree
  end

  def test_skips_correct_symlink_without_prompting
    @home.join(".vimrc").make_symlink(@working.join(".vimrc"))
    $stdin = ExplodingInput.new

    link(".vimrc")

    assert_equal @working.join(".vimrc"), @home.join(".vimrc").readlink
  end

  def test_skips_file_reached_through_a_linked_parent_dir_without_prompting
    @working.join(".bundle").mkpath
    @working.join(".bundle/config").write("BUNDLE_JOBS: 4\n")
    @home.join(".bundle").make_symlink(@working.join(".bundle"))
    $stdin = ExplodingInput.new

    link(".bundle/config")

    assert @home.join(".bundle").symlink?
    refute @working.join(".bundle/config").symlink?
  end

  def test_still_prompts_for_real_conflict
    @home.join(".vimrc").write("mine\n")
    $stdin = StringIO.new("s\n")

    capture_io { link(".vimrc") }

    refute @home.join(".vimrc").symlink?
    assert_equal "mine\n", @home.join(".vimrc").read
  end

  def test_links_missing_target_creating_parent_dirs
    @working.join("bin").mkpath
    @working.join("bin/x").write("#!/bin/sh\n")

    link("bin/x")

    assert_equal @working.join("bin/x"), @home.join("bin/x").readlink
  end

  private

  def link(*linkables)
    Setup::Dotfiles.setup(linkables: linkables, home_dir: @home, working_dir: @working, overwrite_all: false)
  end
end
