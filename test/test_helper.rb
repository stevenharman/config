require "minitest/autorun"
require "stringio"
require "tmpdir"
require_relative "../setup"

# Stands in for Setup::Shell: records every command and answers from stubs.
class FakeShell
  attr_reader :commands

  def initialize
    @commands = []
    @stubs = []
  end

  # Commands starting with cmd_prefix return result (from #run) and output (from #capture).
  def stub(cmd_prefix, result: true, output: "")
    @stubs.unshift([cmd_prefix, result, output])
    self
  end

  def run(*cmd, **_options)
    @commands << cmd
    stubbed = lookup(cmd)
    stubbed ? stubbed[1] : true
  end

  def capture(*cmd)
    @commands << cmd
    stubbed = lookup(cmd)
    stubbed ? stubbed[2] : ""
  end

  def ran?(*cmd)
    commands.include?(cmd)
  end

  def ran_prefix?(*prefix)
    commands.any? { |c| c.first(prefix.size) == prefix }
  end

  private

  def lookup(cmd)
    @stubs.find { |prefix, _, _| cmd.first(prefix.size) == prefix }
  end
end
