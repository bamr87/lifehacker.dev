#!/usr/bin/env ruby
# =============================================================================
# test_aggregate_baseline.rb — what LH_BASELINE_FINDINGS may and may not hide
# -----------------------------------------------------------------------------
# Runs the real aggregate.rb on made-up findings in a private results dir. The
# baseline exists to keep known warnings out of the PR comment. The risk is that
# it hides too much, so most cases here pin what must STILL show: errors, a new
# warning, a second instance in a known file, a raised severity, and everything
# when the baseline is missing or corrupt. It must never move the gate.
#
# No network, no build, stdlib only. Run: ruby scripts/ci/test_aggregate_baseline.rb
# =============================================================================
require 'json'
require 'open3'
require 'rbconfig'
require 'tmpdir'

AGGREGATE = File.join(__dir__, 'aggregate.rb')
# pipeline.yml skips creating the comment when both of these match.
QUIET = ['Gate: PASS', '0 error, 0 warning'].freeze

def finding(severity, file, line: 1, rule: 'some-rule')
  { 'check_id' => 'tokens', 'severity' => severity, 'file' => file, 'line' => line,
    'rule' => rule, 'evidence' => 'e', 'route_to' => 'local' }
end

# One aggregate run. `baseline` is raw file text, or nil to leave the env unset.
def aggregate(findings, baseline: nil)
  Dir.mktmpdir do |dir|
    File.write(File.join(dir, 'tokens.json'), JSON.generate(findings))
    env = { 'LH_RESULTS_DIR' => dir, 'LH_CHANGED_FILES' => nil, 'LH_BASELINE_FINDINGS' => nil }
    if baseline
      env['LH_BASELINE_FINDINGS'] = File.join(dir, 'baseline.jsonl')
      File.write(env['LH_BASELINE_FINDINGS'], baseline) unless baseline == :missing
    end
    out, status = Open3.capture2e(env, RbConfig.ruby, AGGREGATE)
    { out: out, code: status.exitstatus,
      comment: File.read(File.join(dir, 'comment.md'), encoding: 'UTF-8'),
      jsonl: File.read(File.join(dir, 'findings.jsonl'), encoding: 'UTF-8'),
      summary: JSON.parse(File.read(File.join(dir, 'summary.json'), encoding: 'UTF-8')) }
  end
end

failures = []
check = lambda do |desc, ok, run|
  puts(ok ? "  ok   #{desc}" : "  FAIL #{desc}\n#{run[:out]}#{run[:comment]}")
  failures << desc unless ok
end
quiet = ->(run) { QUIET.all? { |s| run[:comment].include?(s) } }

known = [finding('warning', 'a.yml', line: 78), finding('info', 'b.md')]
full  = aggregate(known)
base  = full[:jsonl]
check.call('no baseline: every finding is listed', full[:comment].include?('1 warning, 1 info'), full)

r = aggregate([finding('warning', 'a.yml', line: 81), finding('info', 'b.md')], baseline: base)
check.call('known findings, one on a shifted line: nothing to post', quiet.call(r), r)
check.call('the comment says how many it hid', r[:comment].include?('2 finding(s) already on the base branch hidden'), r)
check.call('findings.jsonl stays complete', r[:jsonl].lines.size == 2, r)
check.call('summary.json still counts them', r[:summary]['warning_count'] == 1 && r[:summary]['total'] == 2, r)

r = aggregate(known + [finding('warning', 'new.yml')], baseline: base)
check.call('a new warning is listed, the known one is not',
           r[:comment].include?('`new.yml:1`') && !r[:comment].include?('`a.yml:78`') && !quiet.call(r), r)

r = aggregate(known + [finding('warning', 'a.yml', line: 90)], baseline: base)
check.call('a second instance in a known file lists both',
           r[:comment].include?('`a.yml:78`') && r[:comment].include?('`a.yml:90`'), r)

r = aggregate([finding('warning', 'b.md')], baseline: base)
check.call('a known info that became a warning is listed', r[:comment].include?('`b.md:1`') && !quiet.call(r), r)

err = [finding('error', 'a.yml')]
r = aggregate(err, baseline: aggregate(err)[:jsonl])
check.call('a known error is still listed and still fails the gate',
           r[:code] == 1 && r[:comment].include?('Gate: FAIL') && r[:comment].include?('`a.yml:1`'), r)

{ 'missing' => :missing, 'corrupt' => "not json\n", 'empty' => '' }.each do |kind, text|
  r = aggregate(known, baseline: text)
  check.call("#{kind} baseline: every finding is listed", r[:code].zero? && r[:comment].include?('1 warning, 1 info'), r)
end

abort("\naggregate baseline contract: #{failures.size} failure(s)") unless failures.empty?
puts "\naggregate baseline contract: all passed"
