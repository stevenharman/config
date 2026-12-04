require_relative "test_helper"

class ReportTest < Minitest::Test
  def setup
    Setup::Report.reset
  end

  def teardown
    Setup::Report.reset
  end

  def test_todo_prints_now_and_again_in_the_summary
    out, _ = capture_io do
      Setup::Report.todo("Sign in to Dropbox")
      puts "lots of brew output"
      Setup::Report.summary
    end

    assert_equal 2, out.scan("👉 Sign in to Dropbox").size
    assert_match(/Still to do:\n.*Sign in to Dropbox\s*\z/m, out)
  end

  def test_failures_are_marked_and_summarized
    out, _ = capture_io do
      Setup::Report.failed("Couldn't install Oh My Zsh")
      Setup::Report.summary
    end

    assert_equal 2, out.scan("❌ Couldn't install Oh My Zsh").size
  end

  def test_no_summary_when_nothing_needs_you
    out, _ = capture_io { Setup::Report.summary }

    assert_empty out
  end

  def test_colors_only_in_a_terminal
    plain, _ = capture_io { Setup::Report.todo("Quit iTerm2") }
    refute_includes plain, "\e["

    tty = StringIO.new
    def tty.tty? = true
    Setup::Report.todo("Quit iTerm2", io: tty)
    assert_includes tty.string, "\e[33m👉 Quit iTerm2\e[0m"

    Setup::Report.failed("Oops", io: tty)
    assert_includes tty.string, "\e[31m❌ Oops\e[0m"
  end
end
