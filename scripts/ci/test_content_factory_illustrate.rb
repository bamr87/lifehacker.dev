#!/usr/bin/env ruby
# =============================================================================
# test_content_factory_illustrate.rb — the post-agent illustrators, executed
# -----------------------------------------------------------------------------
# content-factory used to tell its claude-run agent to run
# `node scripts/preview/illustrate.mjs` from the agent's own Bash tool. That
# nested Claude CLI had no login ("Not logged in"), the prompt said a failure
# "is fine", and so no factory article opened after #653 (2026-09-09) has a
# motif, while the job stayed green (bamr87/lifehacker.dev#842, #846).
#
# The fix moves the illustrator into a job step that runs AFTER the agent. This
# pins both halves:
#
#   static     — the prompt no longer asks the agent to illustrate; the
#                illustrator step follows "Confirm a PR was opened"; a
#                usage_report step meters it; GH_TOKEN comes from the probed
#                ./.github/actions/resolve-gh-token, not a job-level `||`.
#   behaviour  — the step's `run:` block, lifted verbatim from the workflow, is
#                driven with stubbed gh / git / node on PATH, under the shell
#                GitHub uses (bash -eo pipefail), through every path: drawn and
#                pushed, illustrator failed, no article in the PR, push
#                rejected, nothing drawn. Every path exits 0; every failure
#                path names the article in a ::warning::.
#
# weekly-epic.yml had the same nested-CLI defect (#864: the weekly epics #884
# and #951 shipped without a motif) and now runs the same step, so this test
# holds BOTH workflows to the contract. weekly-epic adds two no-op paths of its
# own: pr-result.txt holds a REASON (a thin week), or the URL of a weekly-epic
# PR that was already open before the run — neither may illustrate or warn.
#
# No network, no secrets, stdlib only.
# Run: ruby scripts/ci/test_content_factory_illustrate.rb
# =============================================================================
require 'tmpdir'
require 'fileutils'
require_relative '_lib'

STEP    = 'Illustrate the article (post-agent)'.freeze
ARTICLE = 'pages/_posts/hacks/2026-11-28-test-hack.md'.freeze
BRANCH  = 'content/hack-test'.freeze
PR_URL  = 'https://github.com/bamr87/lifehacker.dev/pull/999'.freeze

# The workflows held to the contract. `warn` is the ::warning:: prefix every
# failure path must carry; `env` is what the step's own `env:` supplies.
WORKFLOWS = [
  { name: 'content-factory', job: 'generate', confirm: 'Confirm a PR was opened',
    path: ENV['LH_CONTENT_FACTORY_WF'] || File.join(LH::ROOT, '.github', 'workflows', 'content-factory.yml'),
    warn: '::warning::content-factory hack:', env: { 'COLLECTION' => 'hack' } },
  { name: 'weekly-epic', job: 'sing', confirm: 'Confirm a result was recorded',
    path: ENV['LH_WEEKLY_EPIC_WF'] || File.join(LH::ROOT, '.github', 'workflows', 'weekly-epic.yml'),
    warn: '::warning::weekly-epic:', env: {}, open_list: true }
].freeze

failures = []
def check(failures, desc, ok, detail = nil)
  puts(ok ? "  ok   #{desc}" : "  FAIL #{desc}#{detail ? "\n         -> #{detail}" : ''}")
  failures << desc unless ok
end

# --- 0. Workflow-independent: the auto-merge guard ----------------------------
puts "\nauto-merge guard"
motif = File.join('_data', 'preview', 'motifs', 'test-hack.svg')
classify = ->(*paths) { IO.popen(['ruby', File.join(LH::ROOT, 'scripts', 'ci', 'classify_changes.rb'), *paths], &:read).split }
kinds = classify.call(motif, ARTICLE)
check(failures, 'a motif SVG classifies as content, not pipeline', kinds == ['content'], kinds.inspect)
check(failures, 'a motif alone classifies as content', classify.call(motif) == ['content'])
check(failures, 'a nested path under motifs/ is not content', classify.call('_data/preview/motifs/x/y.svg') == ['pipeline'])

# --- stubs shared by every behavioural run -----------------------------------
STUBS = {
  'gh' => <<~SH,
    #!/usr/bin/env bash
    echo "gh $*" >> "$CALL_LOG"
    case "$1 $2" in
      "pr view") echo "#{BRANCH}" ;;
      "pr diff") printf '%s' "$STUB_DIFF" ;;
    esac
  SH
  'git' => <<~SH,
    #!/usr/bin/env bash
    echo "git $*" >> "$CALL_LOG"
    for a in "$@"; do
      case "$a" in
        status) [ "$STUB_DRAWN" = 1 ] && echo "?? _data/preview/motifs/test-hack.svg"; exit 0 ;;
        push)   exit "$STUB_PUSH_RC" ;;
      esac
    done
    exit 0
  SH
  'node' => <<~SH
    #!/usr/bin/env bash
    echo "node $*" >> "$CALL_LOG"
    exit "$STUB_NODE_RC"
  SH
}.freeze

# name => stub behaviour + expectations (every workflow)
BASE_CASES = {
  'drawn and pushed'     => { diff: "_data/backlog.yml\n#{ARTICLE}\n", node_rc: 0, drawn: true,  push_rc: 0,
                              warn: false, node: true,  push: true },
  'illustrator failed'   => { diff: "#{ARTICLE}\n", node_rc: 3, drawn: false, push_rc: 0,
                              warn: true,  node: true,  push: false },
  'no article in the PR' => { diff: "_data/backlog.yml\n", node_rc: 0, drawn: true, push_rc: 0,
                              warn: true,  node: false, push: false },
  'push rejected'        => { diff: "#{ARTICLE}\n", node_rc: 0, drawn: true, push_rc: 1,
                              warn: true,  node: true,  push: true },
  'nothing drawn'        => { diff: "#{ARTICLE}\n", node_rc: 0, drawn: false, push_rc: 0,
                              warn: false, node: true,  push: false }
}.freeze
# weekly-epic only: the agent may record a reason, or hand back a PR that was
# already open. Both are a clean no-op: no illustrator, no push, no warning.
WEEKLY_CASES = {
  'pr-result holds a reason' => { diff: "#{ARTICLE}\n", node_rc: 0, drawn: true, push_rc: 0,
                                  result: "Only 2 articles in the window — a thin week is not padded.\n",
                                  warn: false, node: false, push: false, notice: true },
  'PR was already open'      => { diff: "#{ARTICLE}\n", node_rc: 0, drawn: true, push_rc: 0,
                                  open_before: "#{PR_URL}\n",
                                  warn: false, node: false, push: false, notice: true }
}.freeze

total_paths = 0

def run_case(failures, wf, script, bin, tmp, desc, c)
  work = File.join(tmp, "#{wf[:name]}-#{desc.tr(' ', '-')}")
  FileUtils.mkdir_p(work)
  File.write(File.join(work, 'pr-result.txt'), c[:result] || "#{PR_URL}\n")
  runner_temp = File.join(work, 'runner-temp')
  FileUtils.mkdir_p(runner_temp)
  File.write(File.join(runner_temp, 'weekly-epic-open-prs.txt'), c[:open_before] || '')
  log_f = File.join(work, 'calls')
  File.write(log_f, '')

  env = {
    'PATH' => "#{bin}#{File::PATH_SEPARATOR}#{ENV.fetch('PATH')}",
    'CALL_LOG' => log_f, 'RUNNER_TEMP' => runner_temp,
    'GITHUB_OUTPUT' => File.join(work, 'out'),
    'GITHUB_REPOSITORY' => 'bamr87/lifehacker.dev', 'GH_TOKEN' => 'tok-123',
    'STUB_DIFF' => c[:diff], 'STUB_NODE_RC' => c[:node_rc].to_s,
    'STUB_DRAWN' => c[:drawn] ? '1' : '0', 'STUB_PUSH_RC' => c[:push_rc].to_s
  }.merge(wf[:env])
  out   = IO.popen(env, ['bash', '--noprofile', '--norc', '-eo', 'pipefail', '-c', script],
                   chdir: work, err: %i[child out], &:read)
  code  = $?.exitstatus
  calls = File.read(log_f)
  node_called = calls.lines.any? { |l| l.start_with?('node ') }
  push_line   = calls.lines.find { |l| l.start_with?('git ') && l.include?(' push ') }
  tag = "#{wf[:name]} / #{desc}"

  check(failures, "#{tag}: exits 0 (the job still passes)", code.zero?, "got exit #{code}\n#{out}")
  check(failures, "#{tag}: #{c[:warn] ? 'emits' : 'no'} ::warning::", out.include?('::warning::') == c[:warn], out)
  check(failures, "#{tag}: illustrator #{c[:node] ? 'runs' : 'does not run'}", node_called == c[:node], calls)
  check(failures, "#{tag}: #{c[:push] ? 'pushes' : 'does not push'}", !push_line.nil? == c[:push], calls)
  if c[:warn] && c[:node]
    check(failures, "#{tag}: the warning names the workflow and the article",
          out.include?("#{wf[:warn]} no motif for #{ARTICLE}"), out)
  end
  check(failures, "#{tag}: says why in a ::notice::", out.include?('::notice::'), out) if c[:notice]
  return unless desc == 'drawn and pushed'

  check(failures, "#{tag}: illustrates the PR's article",
        calls.include?("node scripts/preview/illustrate.mjs -f #{ARTICLE}"), calls)
  check(failures, "#{tag}: checks out the PR's head branch",
        calls.include?("fetch --no-tags --depth=1 origin #{BRANCH}") && calls.include?("-C #{BRANCH} FETCH_HEAD"), calls)
  check(failures, "#{tag}: commits the motif dir", calls.include?('add -- _data/preview/motifs'), calls)
  check(failures, "#{tag}: pushes to the PR branch with the resolved token (so checks re-run)",
        push_line.to_s.include?('x-access-token:tok-123@github.com/bamr87/lifehacker.dev.git') &&
          push_line.to_s.include?("HEAD:refs/heads/#{BRANCH}"), push_line)
end

Dir.mktmpdir do |tmp|
  bin = File.join(tmp, 'bin')
  FileUtils.mkdir_p(bin)
  STUBS.each do |name, body|
    path = File.join(bin, name)
    File.write(path, body)
    FileUtils.chmod(0o755, path)
  end

  WORKFLOWS.each do |wf|
    # --- 1. Static contract ---------------------------------------------------
    puts "\n#{wf[:name]}: static contract"
    doc   = LH.yload(File.read(wf[:path]))
    job   = doc.dig('jobs', wf[:job])
    check(failures, "#{wf[:name]}: jobs.#{wf[:job]} exists", !job.nil?)
    next if job.nil?

    steps = job['steps'] || []
    agent_i   = steps.index { |s| s['uses'].to_s.include?('claude-run') }
    confirm_i = steps.index { |s| s['name'].to_s.start_with?(wf[:confirm]) }
    illus_i   = steps.index { |s| s['name'] == STEP }
    usage_i   = steps.index { |s| s['run'].to_s.include?('usage_report') }
    token_i   = steps.index { |s| s['uses'] == './.github/actions/resolve-gh-token' }

    check(failures, "#{wf[:name]}: the claude-run agent step exists", !agent_i.nil?)
    prompt = agent_i ? steps[agent_i].dig('with', 'prompt').to_s : ''
    check(failures, "#{wf[:name]}: the agent prompt no longer runs illustrate.mjs", !prompt.include?('illustrate.mjs'),
          'a nested Claude CLI inside the agent has no login — the motif is never drawn')
    check(failures, "#{wf[:name]}: a '#{STEP}' step exists", !illus_i.nil?)
    check(failures, "#{wf[:name]}: it runs after the agent and after '#{wf[:confirm]}'",
          illus_i && agent_i && confirm_i && illus_i > agent_i && illus_i > confirm_i)
    check(failures, "#{wf[:name]}: a usage_report step meters it, after it", usage_i && illus_i && usage_i > illus_i,
          'the illustrator reaches a model outside claude-run; unmetered spend goes dark')
    check(failures, "#{wf[:name]}: no job-level GH_TOKEN (the `secrets.X || github.token` trap)",
          !(job['env'] || {}).key?('GH_TOKEN'))
    check(failures, "#{wf[:name]}: GH_TOKEN comes from ./.github/actions/resolve-gh-token, before the agent",
          token_i && agent_i && token_i < agent_i)
    check(failures, "#{wf[:name]}: the illustrator runs without GH_TOKEN (it needs only the Claude credential)",
          steps[illus_i || 0].to_s.include?('env -u GH_TOKEN timeout'))
    check(failures, "#{wf[:name]}: the step is not continue-on-error (failures are warnings, not hidden)",
          illus_i && !steps[illus_i].key?('continue-on-error'))
    if wf[:open_list]
      list_i = steps.index { |s| s['run'].to_s.include?('weekly-epic-open-prs.txt') }
      check(failures, "#{wf[:name]}: the already-open PRs are recorded before the agent runs",
            list_i && agent_i && list_i < agent_i)
    end
    next if illus_i.nil?

    # --- 2. Behavioural contract: run the shipped script ----------------------
    script = steps[illus_i]['run'].to_s
    cases  = wf[:open_list] ? BASE_CASES.merge(WEEKLY_CASES) : BASE_CASES
    puts "\n#{wf[:name]}: behavioural contract (`#{STEP}` run: block lifted verbatim, bash -eo pipefail)"
    cases.each { |desc, c| run_case(failures, wf, script, bin, tmp, desc, c) }
    total_paths += cases.length
  end
end

puts
if failures.empty?
  puts "post-agent illustrator contract: ALL PASS (#{WORKFLOWS.length} workflows, #{total_paths} paths)"
  exit 0
else
  puts "post-agent illustrator contract: #{failures.length} FAILED"
  failures.each { |f| puts "  - #{f}" }
  exit 1
end
