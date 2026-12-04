require_relative "test_helper"

class HerokuCompletionsTest < Minitest::Test
  REFRESH = ["heroku", "autocomplete", "--refresh-cache"].freeze

  def setup
    Setup::Report.reset
    @home = Pathname(Dir.mktmpdir)
    @zsh_setup = @home.join("Library/Caches/heroku/autocomplete/zsh_setup")
  end

  def teardown
    @home.rmtree
  end

  def test_builds_the_completions_zshrc_looks_for
    shell = heroku_installed(FakeShell.new)
    zsh_setup = @zsh_setup
    shell.define_singleton_method(:run) do |*cmd, **options|
      zsh_setup.dirname.mkpath
      zsh_setup.write("") if cmd == REFRESH
      super(*cmd, **options)
    end

    out = apply(shell)

    assert shell.ran?(*REFRESH)
    assert_includes out, "Heroku"
    assert_empty Setup::Report.items
  end

  def test_leaves_existing_completions_alone
    @zsh_setup.dirname.mkpath
    @zsh_setup.write("")
    shell = heroku_installed(FakeShell.new)

    apply(shell)

    refute shell.ran?(*REFRESH)
  end

  def test_reports_when_the_completions_still_are_not_there
    shell = heroku_installed(FakeShell.new)

    apply(shell)

    assert Setup::Report.items.any? { |line, _| line.include?("heroku autocomplete") }
  end

  def test_skips_without_the_heroku_cli
    shell = FakeShell.new

    apply(shell)

    refute shell.ran?(*REFRESH)
  end

  def test_does_nothing_on_linux
    shell = heroku_installed(FakeShell.new)

    Setup::HerokuCompletions.new(home_dir: @home, host: "x86_64-pc-linux-gnu", shell: shell).apply

    assert_empty shell.commands
  end

  private

  def heroku_installed(shell) = shell.stub(["which", "heroku"], output: "/opt/homebrew/bin/heroku\n")

  def apply(shell)
    out, _ = capture_io do
      Setup::HerokuCompletions.new(home_dir: @home, host: "arm64-apple-darwin27", shell: shell).apply
    end
    out
  end
end
