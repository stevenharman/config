require_relative "test_helper"

class ClaudeGithubMcpTest < Minitest::Test
  # Bootstrap runs setup with stdin on /dev/tty, which Claude Code can't
  # watch (Bun's kqueue fails with EINVAL), so claude must get /dev/null.
  def test_claude_never_reads_the_terminal
    mcp = Setup::ClaudeGithubMcp.new(home_dir: "/Users/someone")
    calls = []
    mcp.define_singleton_method(:system) do |*cmd, **options|
      calls << [cmd, options]
      true
    end

    out, _ = capture_io { mcp.configure }

    claude_calls = calls.select { |cmd, _| cmd.first == "claude" }
    refute_empty claude_calls, "configure didn't run claude (output: #{out})"
    claude_calls.each do |cmd, options|
      assert_equal File::NULL, options[:in], "#{cmd.join(" ")} reads stdin"
    end
  end
end
