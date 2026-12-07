#!/usr/bin/env ruby
# =============================================================================
# test_auto_update_sweep.rb — auto-update's sweep, executed against real git
# -----------------------------------------------------------------------------
# On 2026-12-06 the sweep pushed to #946's branch two seconds after auto-merge
# had merged and deleted it. The refused push ended the step, so #945, next in
# the list, was never synced and waited six hours. When the timing fell the
# other way the push succeeded and recreated the deleted branch (#872, #944).
#
# This lifts the sweep's `run:` block verbatim from the workflow and runs it
# under GitHub's shell (bash -e) in throwaway repos, with two open PRs. The
# first one's branch changes after the sweep has merged main into it and before
# the push (the stubbed `ruby`, which stands in for the artifact lint, is the
# hook for that):
#
#   merged and deleted  -> exit 0, branch stays deleted, second PR synced
#   head moved, PR open -> exit 1, the new head is kept, second PR synced
#   nothing happens     -> exit 0, both synced
#
# No network, no secrets, stdlib + git. Run: ruby scripts/ci/test_auto_update_sweep.rb
# =============================================================================
require 'tmpdir'
require 'fileutils'
require 'open3'
require_relative '_lib'

WF_PATH = ENV['LH_AUTO_UPDATE_WF'] || File.join(LH::ROOT, '.github', 'workflows', 'auto-update.yml')

failures = []
def check(failures, desc, ok, detail = nil)
  puts(ok ? "  ok   #{desc}" : "  FAIL #{desc}#{detail ? "\n         -> #{detail}" : ''}")
  failures << desc unless ok
end

steps = LH.yload(File.read(WF_PATH)).dig('jobs', 'sync', 'steps') || []
sweep = steps.find { |s| s['name'].to_s.start_with?('Merge main into each open content PR') }
abort("no sweep step in #{WF_PATH}") unless sweep

GIT_ENV = {
  'GIT_CONFIG_GLOBAL' => File::NULL, 'GIT_CONFIG_NOSYSTEM' => '1',
  'GIT_AUTHOR_NAME' => 't', 'GIT_AUTHOR_EMAIL' => 't@example.invalid',
  'GIT_COMMITTER_NAME' => 't', 'GIT_COMMITTER_EMAIL' => 't@example.invalid'
}.freeze

def git(dir, *args)
  out, status = Open3.capture2e(GIT_ENV, 'git', '-C', dir, *args)
  abort("git #{args.join(' ')} failed: #{out}") unless status.success?
  out.strip
end

def commit(dir, file)
  File.write(File.join(dir, file), "#{file}\n")
  git(dir, 'add', file)
  git(dir, 'commit', '-q', '-m', file)
end

def stub(bin, name, body)
  path = File.join(bin, name)
  File.write(path, "#!/usr/bin/env bash\n#{body}")
  FileUtils.chmod(0o755, path)
end

# [description, git command the hook runs, first PR's state, exit, first branch afterwards]
CASES = [
  ['merged and deleted mid-sweep', 'git -C "$ORIGIN" update-ref -d refs/heads/one', 'MERGED', 0, :gone],
  ['head moved, PR still open', 'git -C "$ORIGIN" update-ref refs/heads/one refs/heads/moved', 'OPEN', 1, :moved],
  ['nothing happens', 'true', 'OPEN', 0, :synced]
].freeze

CASES.each do |desc, hook, state, want_exit, want_first|
  puts "\n#{desc}"
  Dir.mktmpdir do |tmp|
    origin = File.join(tmp, 'origin.git')
    work   = File.join(tmp, 'work')
    bin    = File.join(tmp, 'bin')
    FileUtils.mkdir_p(bin)
    git(tmp, 'init', '-q', '--bare', '-b', 'main', origin)
    git(tmp, 'init', '-q', '-b', 'main', work)
    git(work, 'remote', 'add', 'origin', origin)
    commit(work, 'base')
    %w[one two].each { |b| git(work, 'checkout', '-q', '-b', b, 'main'); commit(work, b) }
    git(work, 'checkout', '-q', '-b', 'moved', 'one')
    commit(work, 'moved')
    git(work, 'checkout', '-q', 'main')
    commit(work, 'newer-main')
    git(work, 'push', '-q', 'origin', 'main', 'one', 'two', 'moved')
    git(work, 'fetch', '-q', 'origin')

    stub(bin, 'gh', <<~SH)
      case "$1 $2" in
        "pr list") printf '1 one\\n2 two\\n' ;;
        "pr view") echo "$PR_STATE" ;;
        *) echo "unexpected gh call: $*" >&2; exit 1 ;;
      esac
    SH
    stub(bin, 'ruby', <<~SH)
      [ "$(git branch --show-current)" = "auto-update/one" ] || exit 0
      #{hook}
    SH

    env = GIT_ENV.merge(
      'PATH' => "#{bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}", 'ORIGIN' => origin, 'PR_STATE' => state,
      'GITHUB_WORKSPACE' => work, 'GITHUB_REPOSITORY' => 'bamr87/lifehacker.dev',
      'GITHUB_STEP_SUMMARY' => File.join(tmp, 'summary')
    )
    out, status = Open3.capture2e(env, 'bash', '--noprofile', '--norc', '-e', '-c', sweep['run'], chdir: work)

    heads = git(origin, 'for-each-ref', '--format=%(refname:short) %(objectname)', 'refs/heads').lines.to_h(&:split)
    has_main = ->(b) { heads[b] && git(origin, 'merge-base', heads[b], 'main') == heads['main'] }
    first = if heads['one'].nil? then :gone
            elsif heads['one'] == heads['moved'] then :moved
            elsif has_main.call('one') then :synced
            else :stale
            end

    check(failures, "#{desc}: exit #{want_exit}", status.exitstatus == want_exit, "got #{status.exitstatus}\n#{out}")
    check(failures, "#{desc}: first branch is #{want_first}", first == want_first, "got #{first}")
    check(failures, "#{desc}: the second PR is still synced", has_main.call('two'), out)
    check(failures, "#{desc}: #{want_exit.zero? ? 'no' : 'an'} ::error::", out.include?('::error::') == !want_exit.zero?, out)
  end
end

puts
if failures.empty?
  puts "auto-update sweep contract: ALL PASS (#{CASES.length} cases)"
  exit 0
else
  puts "auto-update sweep contract: #{failures.length} FAILED"
  failures.each { |f| puts "  - #{f}" }
  exit 1
end
