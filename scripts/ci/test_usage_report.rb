#!/usr/bin/env ruby
# =============================================================================
# test_usage_report.rb — a failed AI call must be visible, and labelled as one
# -----------------------------------------------------------------------------
# From 2026-11-25 to 2026-12-06 every content-factory job had a nested
# illustrator call refused with "Not logged in". The job summary called it
# "AI call failed (success)", the PR comment showed a blank $0.0000 row and
# claimed a metered API key had been used, and the run page showed nothing.
#
# This runs the real usage.rb and usage_report.rb with a stubbed `gh`, and pins
# what each kind of job reports. No network, no secrets, stdlib only.
# Run: ruby scripts/ci/test_usage_report.rb
# =============================================================================
require 'json'
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'rbconfig'
require_relative '_lib'

USAGE   = File.join(LH::ROOT, 'scripts', 'ai', 'usage.rb')
REPORT  = File.join(LH::ROOT, 'scripts', 'ai', 'usage_report.rb')
METERED = 'metered API key'.freeze

failures = []
def check(failures, desc, ok, detail = nil)
  puts(ok ? "  ok   #{desc}" : "  FAIL #{desc}#{detail ? "\n         -> #{detail}" : ''}")
  failures << desc unless ok
end

# What `claude -p --output-format json` returns for a refused login, and for a
# call that worked.
REFUSED = { 'subtype' => 'success', 'is_error' => true, 'result' => 'Not logged in · Please run /login',
            'session_id' => 'refused', 'num_turns' => 1, 'duration_ms' => 100, 'total_cost_usd' => 0,
            'usage' => {}, 'modelUsage' => {} }.freeze
WORKED  = { 'subtype' => 'success', 'is_error' => false, 'result' => 'done', 'session_id' => 'worked',
            'num_turns' => 29, 'duration_ms' => 1000, 'total_cost_usd' => 1.0762,
            'usage' => { 'input_tokens' => 52, 'output_tokens' => 18_787 },
            'modelUsage' => { 'claude-opus-5-5' => { 'inputTokens' => 52, 'outputTokens' => 18_787, 'costUSD' => 1.0762 } } }.freeze

# One throwaway CI job: record calls into it, then report.
class Job
  def initialize(tmp)
    @tmp = tmp
    bin = File.join(tmp, 'bin')
    FileUtils.mkdir_p(bin)
    File.write(File.join(bin, 'gh'), <<~SH)
      #!/usr/bin/env bash
      while [ $# -gt 0 ]; do
        if [ "$1" = "--input" ]; then cp "$2" "$COMMENT_FILE"; exit 0; fi
        shift
      done
      echo '[]'
    SH
    FileUtils.chmod(0o755, File.join(bin, 'gh'))
    @env = {
      'PATH' => "#{bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}", 'RUNNER_TEMP' => tmp,
      'AI_USAGE_DIR' => File.join(tmp, 'ai-usage'), 'COMMENT_FILE' => File.join(tmp, 'comment.json'),
      'GITHUB_ACTIONS' => 'true', 'GITHUB_REPOSITORY' => 'bamr87/lifehacker.dev', 'GITHUB_RUN_ID' => '1',
      'GITHUB_JOB' => 'generate', 'GITHUB_WORKFLOW' => 'content-factory', 'GITHUB_EVENT_PATH' => nil,
      'GITHUB_OUTPUT' => File.join(tmp, 'output'), 'GITHUB_STEP_SUMMARY' => File.join(tmp, 'summary.md'),
      'GH_TOKEN' => 'stub', 'CLAUDE_CODE_OAUTH_TOKEN' => nil, 'ANTHROPIC_API_KEY' => nil, 'AI_ROLE' => nil
    }
    FileUtils.mkdir_p(@env['AI_USAGE_DIR'])
  end

  def call(payload, agent: '', rc: 0, **env)
    file = File.join(@tmp, 'result.json')
    File.write(file, JSON.generate(payload))
    Open3.capture2e(@env.merge(env.transform_keys(&:to_s)), RbConfig.ruby, USAGE, 'ingest-claude', file, '--agent', agent, '--rc', rc.to_s)
  end

  def report
    out, status = Open3.capture2e(@env, RbConfig.ruby, REPORT, '--pr', '1', chdir: @tmp)
    abort("usage_report.rb failed: #{out}") unless status.success?
    out
  end

  def summary = read('GITHUB_STEP_SUMMARY')
  def comment = (c = read('COMMENT_FILE')).empty? ? '' : JSON.parse(c)['body']

  private

  def read(key) = File.exist?(@env[key]) ? File.read(@env[key], encoding: 'UTF-8') : ''
end

def job = Dir.mktmpdir { |tmp| yield Job.new(tmp) }

puts "\na refused illustrator inside a good OAuth run"
job do |j|
  j.call(REFUSED, rc: 1, AI_ROLE: 'illustrator')
  j.call(WORKED, agent: 'grow-lifehacker', CLAUDE_CODE_OAUTH_TOKEN: 'stub')
  out = j.report
  want = 'illustrator (exit 1): Not logged in · Please run /login'
  check(failures, 'one ::warning:: names the call and the reason', out.scan('::warning::').size == 1 && out.include?(want), out)
  check(failures, 'the summary names the illustrator and the exit code', j.summary.include?('**illustrator failed** (exit 1): Not logged in'), j.summary)
  check(failures, 'the summary never says failed (success)', !j.summary.include?('success'), j.summary)
  check(failures, 'the PR comment marks the row as failed', j.comment.match?(/illustrator.*\| ❌ failed \|/), j.comment)
  check(failures, 'the PR comment does not claim a metered key', !j.comment.include?(METERED), j.comment)
  check(failures, 'the PR comment says the billed calls ran on OAuth', j.comment.include?('(OAuth)'), j.comment)

  before = j.summary
  j.report
  check(failures, 'a second report in the same job adds nothing', j.summary == before, j.summary)
end

puts "\na call on a metered key"
job do |j|
  j.call(WORKED, agent: 'grow-lifehacker', ANTHROPIC_API_KEY: 'stub')
  out = j.report
  check(failures, 'no ::warning::', !out.include?('::warning::'), out)
  check(failures, 'the PR comment says a metered key was used', j.comment.include?(METERED), j.comment)
end

puts "\na call with no recorded credential"
job do |j|
  j.call(WORKED)
  j.report
  check(failures, 'the PR comment claims neither OAuth nor a metered key',
        !j.comment.include?(METERED) && !j.comment.include?('(OAuth)'), j.comment)
end

puts "\na job with no records (killed mid-call, or no call made)"
job do |j|
  j.report
  check(failures, 'the summary says usage unknown', j.summary.include?('Usage unknown'), j.summary)
  check(failures, 'no PR comment is written', j.comment.empty?, j.comment)
end

puts
if failures.empty?
  puts 'usage report contract: ALL PASS'
  exit 0
else
  puts "usage report contract: #{failures.length} FAILED"
  failures.each { |f| puts "  - #{f}" }
  exit 1
end
