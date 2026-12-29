#!/usr/bin/env ruby
# =============================================================================
# lint_frontmatter.rb — per-collection front-matter schema validator
# -----------------------------------------------------------------------------
# Enforces, per collection, the keys the grow-lifehacker SKILL.md templates
# promise. Errors block the merge gate; style nits (a too-long SEO description)
# are warnings so the gate stays green on existing content while still steering
# future drafts. Stdlib only. Run: ruby scripts/ci/lint_frontmatter.rb
# =============================================================================
require_relative '_lib'
require_relative '../fleet/authors' # Fleet::Authors::SECTION_AUTHORS (desk bylines)

authors = (LH.yload(LH.read(File.join(LH::ROOT, '_data', 'authors.yml'))) rescue {})
AUTHOR_KEYS = authors.is_a?(Hash) ? authors.keys.map(&:to_s) : []
# The theme's book layout prints `author:` as it is written, so a picture book
# carries the author's name where every other page carries the key.
AUTHOR_NAMES = authors.is_a?(Hash) ? authors.values.map { |a| a['name'].to_s if a.is_a?(Hash) }.compact : []

# dir, section kind, and the category each item must carry. Since issue #337 the
# hacks/tools/field-notes are all `posts` under pages/_posts/<section>/, so the
# section is identified by the required `categories:[<category>]`, not a
# `collection:` key, and every item obeys the dated-post filename rule.
SPECS = [
  { dir: 'pages/_posts/hacks',       kind: 'hacks',       category: 'Hacks' },
  { dir: 'pages/_posts/tools',       kind: 'tools',       category: 'Tools' },
  { dir: 'pages/_posts/field-notes', kind: 'field-notes', category: 'Field Notes' },
  { dir: 'pages/_posts/wire',        kind: 'wire',        category: 'The Wire' },
  { dir: 'pages/_docs',              kind: 'docs', lenient: true }
]

# An agency published as a collection (_data/agencies.yml `published:`,
# docs/adr/0003-agencies-as-collections.md) is held to the lenient gate, through
# its nested directories. Its banners come from `defaults:` scopes in _config.yml
# rather than each page's own front matter, so the missing-preview nudge — which
# reads front matter only — is skipped for it.
agency_registry = (LH.yload(LH.read(File.join(LH::ROOT, '_data', 'agencies.yml'))) rescue nil)
((agency_registry || {})['agencies'] || []).flat_map { |a| a['sites'] || [] }.each do |site|
  pub = site['published'] or next
  SPECS << { dir: "pages/_#{pub['collection']}", kind: pub['collection'], lenient: true, recursive: true, preview_from_defaults: true }
end

COMMON = %w[title description date author excerpt tags] # hacks/tools/posts
findings = []

# --- Changed-file scoping ----------------------------------------------------
# Mirror lint_brand.rb's explicit-list scoping so the MCP (and parallel CI) can
# validate ONE draft with a single-file call instead of globbing all four dirs
# and post-filtering. Resolution: LH_FRONTMATTER_CHANGED_FILES, else the shared
# LH_CHANGED_FILES (the content-PR whole-report scope). The value is a path to a
# newline-list file OR an inline whitespace/comma list. Unset => nil => full
# scan (behavior identical to before). A single content path scopes to itself and
# is never mis-read as a list file.
def lh_fm_clean_paths(text)
  text.to_s.split(/\r?\n/).map { |p| p.strip.sub(%r{\A\./}, '') }.reject(&:empty?)
end

def lh_fm_scope
  raw = ENV['LH_FRONTMATTER_CHANGED_FILES'].to_s.strip
  raw = ENV['LH_CHANGED_FILES'].to_s.strip if raw.empty?
  return nil if raw.empty?
  listfile = File.file?(raw) && !raw.match?(%r{\A(?:\./)?pages/_[^/]+/.+\.md\z})
  lh_fm_clean_paths(listfile ? File.read(raw, encoding: 'UTF-8') : raw.gsub(/[\s,]+/, "\n"))
end
SCOPE = lh_fm_scope
warn "[frontmatter] scope: #{SCOPE ? "#{SCOPE.size} changed file(s)" : 'full repo'}"

def present?(v)
  return false if v.nil?
  return !v.empty? if v.respond_to?(:empty?)
  true
end

SPECS.each do |spec|
  Dir.glob(File.join(LH::ROOT, spec[:dir], spec[:recursive] ? '**/*.md' : '*.md')).sort.each do |path|
    next if SCOPE && !SCOPE.include?(LH.rel(path))
    fm, = LH.parse(path)
    rel = LH.rel(path)

    unless fm
      findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                             rule: 'no-front-matter', file: rel,
                             evidence: 'file has no parseable YAML front matter')
      next
    end

    required = spec[:lenient] ? %w[title description] : COMMON
    required.each do |k|
      next if present?(fm[k])
      findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                             rule: "missing-key:#{k}", file: rel,
                             evidence: "required key `#{k}` is missing or empty")
    end

    # description length: SEO soft cap, warn-only (existing content runs ~170).
    if present?(fm['description']) && fm['description'].to_s.length > 160
      findings << LH.finding(check_id: 'frontmatter', severity: 'warning',
                             rule: 'description-too-long', file: rel,
                             evidence: "#{fm['description'].to_s.length} chars (SEO cap is 160)")
    end

    # preview banner: every new article should ship one (the post card, og:image,
    # and article banner all render from `preview:`). Warn-only so the gate stays
    # green on the pre-existing posts that predate the wiring, while steering
    # every new draft to run `scripts/generate-preview-images.sh -f <file>`, which
    # stamps this line. See _config.yml `preview_images` + the grow-lifehacker skill.
    unless present?(fm['preview']) || spec[:preview_from_defaults]
      findings << LH.finding(check_id: 'frontmatter', severity: 'warning',
                             rule: 'missing-preview', file: rel,
                             evidence: 'no `preview:` banner — run scripts/generate-preview-images.sh -f <file>')
    end

    # author must be a known persona key (a known name, on a book's cover).
    known = fm['layout'] == 'book' ? AUTHOR_NAMES : AUTHOR_KEYS
    if present?(fm['author']) && !known.include?(fm['author'].to_s)
      findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                             rule: 'unknown-author', file: rel,
                             evidence: "author `#{fm['author']}` is not a #{fm['layout'] == 'book' ? 'name' : 'key'} in _data/authors.yml")
    end

    # A desk section (fleet/authors.rb SECTION_AUTHORS: The Wire is rhea's)
    # carries its desk persona's byline and no other. The rotation already picks
    # it; this makes a hand-set or drifted byline fail the gate instead of
    # shipping a dispatch under the wrong mask.
    desk = Fleet::Authors::SECTION_AUTHORS[spec[:kind]]
    if desk && present?(fm['author']) && fm['author'].to_s != desk
      findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                             rule: 'wrong-desk-byline', file: rel,
                             evidence: "#{spec[:category]} is #{desk}'s desk — author must be `#{desk}`, got `#{fm['author']}`")
    end

    # tags must be a non-empty array (skip for lenient docs).
    unless spec[:lenient]
      unless fm['tags'].is_a?(Array) && !fm['tags'].empty?
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'tags-not-array', file: rel,
                               evidence: 'tags must be a non-empty array')
      end
    end

    # date: parseable and not in the future (no show_drafts in production).
    if present?(fm['date'])
      d = fm['date'].is_a?(Date) ? fm['date'] : (Date.parse(fm['date'].to_s) rescue nil)
      if d.nil?
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'invalid-date', file: rel,
                               evidence: "date `#{fm['date']}` is not parseable")
      elsif d > Date.today
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'future-date', file: rel,
                               evidence: "date #{d} is in the future")
      end
    end

    unless spec[:lenient]
      # Every news item declares its section via `categories:[<category>]`.
      cats = fm['categories']
      unless cats.is_a?(Array) && cats.map(&:to_s).include?(spec[:category])
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'wrong-section-category', file: rel,
                               evidence: "must list `#{spec[:category]}` in categories, got #{cats.inspect}")
      end

      # Tools still lead with a verdict.
      if spec[:kind] == 'tools' && !present?(fm['verdict'])
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'missing-key:verdict', file: rel,
                               evidence: 'a tool review must carry a non-empty verdict')
      end

      # Wire dispatches show their work: the press charter (identity.yml
      # `press_charter`) makes `sources:` load-bearing — the list of URLs the
      # story was reported from. No sources, no dispatch.
      if spec[:kind] == 'wire'
        srcs = fm['sources']
        unless srcs.is_a?(Array) && srcs.any? { |s| s.to_s.strip =~ %r{\Ahttps?://} }
          findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                                 rule: 'missing-key:sources', file: rel,
                                 evidence: 'a wire dispatch must pin a non-empty `sources:` list of http(s) URLs (press charter: show the work)')
        end
      end

      # All sections are posts now: dated filename that matches the front matter.
      base = File.basename(path)
      if base =~ /\A(\d{4})-(\d{2})-(\d{2})-/
        fdate = (Date.new($1.to_i, $2.to_i, $3.to_i) rescue nil)
        d = fm['date'].is_a?(Date) ? fm['date'] : (Date.parse(fm['date'].to_s) rescue nil)
        if fdate && d && fdate != d
          findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                                 rule: 'filename-date-mismatch', file: rel,
                                 evidence: "filename date #{fdate} != front-matter date #{d}")
        end
      else
        findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                               rule: 'bad-post-filename', file: rel,
                               evidence: 'post filename must start with YYYY-MM-DD-')
      end
    end
  end
end

# --- Encoding ------------------------------------------------------------------
# Every markdown file the harness may read must be valid UTF-8. LH.read scrubs bad
# bytes so no lint crashes on one, which means the file itself has to be named
# here — or the scrub would quietly hide it (#1028). Tracked plus untracked,
# non-ignored files (a new draft counts); falls back to a glob without git.
def lh_markdown_files
  out = IO.popen(['git', '-C', LH::ROOT, 'ls-files', '-z', '--cached', '--others', '--exclude-standard', '--', '*.md'],
                 err: File::NULL, &:read)
  raise 'git ls-files failed' unless $?.success?
  out.split("\0").reject(&:empty?).map { |f| File.join(LH::ROOT, f) }
rescue StandardError
  Dir.glob(File.join(LH::ROOT, '**', '*.md')).reject { |f| LH.rel(f) =~ %r{\A(_site|node_modules|vendor|test-results)/} }
end

lh_markdown_files.uniq.sort.each do |path|
  next unless File.file?(path)
  rel = LH.rel(path)
  next if SCOPE && !SCOPE.include?(rel)
  next if LH.valid_utf8?(path)
  findings << LH.finding(check_id: 'frontmatter', severity: 'error',
                         rule: 'invalid-utf8', file: rel,
                         evidence: 'file is not valid UTF-8; re-save it as UTF-8 (the harness read it with the bad bytes replaced by U+FFFD)')
end

errs = LH.write('frontmatter', findings)
exit(errs.zero? ? 0 : 1)
