#!/usr/bin/env ruby
# =============================================================================
# lint_agencies.rb — the agencies registry and the trees it describes agree
# -----------------------------------------------------------------------------
# lifehacker.dev holds its sub-agencies as self-contained site trees under
# agencies/, described in _data/agencies.yml (agencies/README.md,
# docs/adr/0002-agencies.md). Four things can go wrong quietly, and this check
# makes each one loud:
#
#   * A tree nobody registered, or a registered tree that is not there. The
#     registry is how the platform (zer0-CMS) and a reader find a site and learn
#     where it came from; a tree outside it has no provenance.
#   * A site whose provenance is missing. `source:` is written by
#     scripts/agencies/import.rb; a row without it was typed by hand.
#   * `agencies` missing from `_config.yml` `exclude:`. Production is GitHub's
#     own Pages build of the WHOLE repository, while the CI overlay build copies
#     only pages/, _data/, _includes/ and assets/ — so without that exclude
#     every agency page would be published on the apex domain by a build no gate
#     ever saw. This is the one error here that protects readers.
#   * An agency a reader cannot reach, or a desk without its style. A desk
#     (`departments:`) is a page, a stylesheet, a banner and a menu entry that
#     share its key, and an agency's `defaults:` scope must name the same desk as
#     its row (docs/adr/0004-agency-departments.md).
#
# It does not re-check a tree against its source: a `home` tree is edited here
# and is supposed to drift from its import. `import.rb --verify` answers that
# question on demand.
#
# Stdlib only. Run: ruby scripts/ci/lint_agencies.rb
# =============================================================================
require_relative '_lib'

REGISTRY_REL = '_data/agencies.yml'
AGENCIES_DIR = File.join(LH::ROOT, 'agencies')
SOURCE_KEYS  = %w[repo path commit imported files tree_sha256].freeze

findings = []
add = lambda do |severity, rule, evidence, file = REGISTRY_REL|
  findings << LH.finding(check_id: 'agencies', severity: severity, rule: rule, file: file, evidence: evidence)
end

def child_dirs(dir)
  return [] unless Dir.exist?(dir)
  Dir.children(dir).select { |c| File.directory?(File.join(dir, c)) }.sort
end

registry_path = File.join(LH::ROOT, REGISTRY_REL)
registry = File.exist?(registry_path) ? (LH.yload(LH.read(registry_path)) rescue nil) : nil

if registry.nil?
  # No registry and no trees is a repository without agencies — nothing to check.
  add.call('error', 'registry-missing', 'agencies/ holds site trees but _data/agencies.yml is missing or unreadable') unless child_dirs(AGENCIES_DIR).empty?
  exit LH.write('agencies', findings).zero? ? 0 : 1
end

add.call('error', 'schema', "schema is #{registry['schema'].inspect}, expected \"agencies/v1\"") unless registry['schema'] == 'agencies/v1'

agencies = registry['agencies'].is_a?(Array) ? registry['agencies'] : []
departments = registry['departments'].is_a?(Array) ? registry['departments'] : []
desk_keys = departments.map { |d| d['key'].to_s }
SKINS = %w[air aqua dirt neon mint plum sunrise].freeze # zer0-mistakes _data/theme_skins.yml
seen_keys  = {}
seen_paths = {}
expected   = {}   # agency key => the site directory names it must hold (network) or nil (single)

agencies.each do |agency|
  key = agency['key'].to_s
  if key.empty?
    add.call('error', 'agency-key', 'an agency has no key')
    next
  end
  add.call('error', 'agency-key', "agency #{key} is listed twice") if seen_keys[key]
  seen_keys[key] = true
  %w[name beat].each { |f| add.call('error', 'agency-field', "agency #{key} has no #{f}") if agency[f].to_s.strip.empty? }
  add.call('error', 'agency-department', "agency #{key} is on the desk #{agency['department'].inspect}, which `departments:` does not list") unless desk_keys.include?(agency['department'].to_s)
  kind = agency['kind']
  add.call('error', 'agency-kind', "agency #{key} has kind #{kind.inspect}; it is single or network") unless %w[single network].include?(kind)
  sites = agency['sites'].is_a?(Array) ? agency['sites'] : []
  add.call('error', 'agency-sites', "agency #{key} lists no sites") if sites.empty?
  add.call('error', 'agency-kind', "agency #{key} is single but lists #{sites.size} sites") if kind == 'single' && sites.size > 1
  expected[key] = kind == 'network' ? [] : nil

  site_keys = {}
  sites.each do |site|
    skey = site['key'].to_s
    path = site['path'].to_s
    where = "#{key}/#{skey.empty? ? '?' : skey}"
    add.call('error', 'site-key', "#{where}: a site has no key") if skey.empty?
    add.call('error', 'site-key', "#{where}: listed twice in the agency") if site_keys[skey]
    site_keys[skey] = true
    want = kind == 'network' ? "agencies/#{key}/#{skey}" : "agencies/#{key}"
    add.call('error', 'site-path', "#{where}: path is #{path.inspect}, expected #{want} (single: agencies/<agency>; network: agencies/<agency>/<site>)") unless path == want
    add.call('error', 'site-path', "#{where}: #{path} is also the path of #{seen_paths[path]}") if seen_paths[path]
    seen_paths[path] = where
    expected[key] << skey if kind == 'network'
    add.call('error', 'site-custody', "#{where}: custody is #{site['custody'].inspect}; it is home or mirror") unless %w[home mirror].include?(site['custody'])

    source = site['source']
    if source.is_a?(Hash)
      missing = SOURCE_KEYS.reject { |k| source.key?(k) && !source[k].to_s.strip.empty? }
      add.call('error', 'site-source', "#{where}: source lacks #{missing.join(', ')} — import it with scripts/agencies/import.rb, which writes them") unless missing.empty?
      add.call('error', 'site-source', "#{where}: source.commit #{source['commit'].inspect} is not a full commit id") if source['commit'] && source['commit'].to_s !~ /\A[0-9a-f]{40}\z/
    else
      add.call('error', 'site-source', "#{where}: no source block — every tree records where it came from")
    end

    abs = File.join(LH::ROOT, path)
    if !Dir.exist?(abs)
      add.call('error', 'site-missing', "#{where}: #{path} is registered but is not a directory", path)
    elsif Dir.glob('**/*', File::FNM_DOTMATCH, base: abs).none? { |p| File.file?(File.join(abs, p)) }
      add.call('error', 'site-empty', "#{where}: #{path} holds no files", path)
    end
  end
end

# Every directory under agencies/ belongs to a registered agency, and inside a
# network every directory is a registered site. agencies/README.md is the one
# file allowed beside the trees.
child_dirs(AGENCIES_DIR).each do |dir|
  unless expected.key?(dir)
    add.call('error', 'unregistered-tree', "agencies/#{dir} is not an agency in _data/agencies.yml — register it, then import it with scripts/agencies/import.rb", "agencies/#{dir}")
    next
  end
  next if expected[dir].nil?
  child_dirs(File.join(AGENCIES_DIR, dir)).each do |sub|
    next if expected[dir].include?(sub)
    add.call('error', 'unregistered-tree', "agencies/#{dir}/#{sub} is not a site of the #{dir} agency in _data/agencies.yml", "agencies/#{dir}/#{sub}")
  end
end
if Dir.exist?(AGENCIES_DIR)
  (Dir.children(AGENCIES_DIR).select { |c| File.file?(File.join(AGENCIES_DIR, c)) } - ['README.md']).sort.each do |stray|
    add.call('error', 'stray-file', "agencies/#{stray} sits beside the trees; only README.md lives there", "agencies/#{stray}")
  end
end

config = (LH.yload(LH.read(File.join(LH::ROOT, '_config.yml'))) rescue {}) || {}

# A published site (scripts/agencies/promote.rb writes the `published:` block)
# has its pages in a collection this site's config declares, at the path the
# registry says, and is written here: a mirror is never published.
collections = config['collections'].is_a?(Hash) ? config['collections'] : {}
published_as = {}
agencies.each do |agency|
  (agency['sites'].is_a?(Array) ? agency['sites'] : []).each do |site|
    pub = site['published'] or next
    where = "#{agency['key']}/#{site['key']}"
    unless pub.is_a?(Hash) && %w[collection url date pages].all? { |k| !pub[k].to_s.strip.empty? }
      add.call('error', 'published-block', "#{where}: published lacks one of collection, url, date, pages — scripts/agencies/promote.rb writes them")
      next
    end
    name = pub['collection'].to_s
    add.call('error', 'published-mirror', "#{where}: published while custody is #{site['custody'].inspect} — only a site written here (home) is published here") unless site['custody'] == 'home'
    add.call('error', 'published-collection', "#{where}: the #{name} collection is published under #{published_as[name]} already") if published_as[name]
    published_as[name] = where
    add.call('error', 'published-url', "#{where}: published.url #{pub['url'].inspect} must start and end with /") unless pub['url'].to_s =~ %r{\A/.+/\z}
    dir = File.join(LH::ROOT, 'pages', "_#{name}")
    if !Dir.exist?(dir) || Dir.glob(File.join(dir, '**', '*.md')).empty?
      add.call('error', 'published-collection', "#{where}: pages/_#{name}/ holds no pages", "pages/_#{name}")
    end
    unless collections[name].is_a?(Hash) && collections[name]['output']
      add.call('error', 'published-collection', "#{where}: the #{name} collection is not declared with `output: true` under `collections:` in _config.yml, so none of its pages is built", '_config.yml')
    end
  end
end

# Every agency has a front door, and every desk is wired in all its places.
navigation = (LH.yload(LH.read(File.join(LH::ROOT, '_data', 'navigation', 'main.yml'))) rescue nil)
menu = Array(navigation).flat_map { |item| [item['url']] + Array(item['children']).map { |c| c['url'] } }.compact
scopes = Array(config['defaults']).to_h { |d| [d.dig('scope', 'path').to_s, d['values'] || {}] }
agencies.each do |agency|
  (agency['sites'].is_a?(Array) ? agency['sites'] : []).each do |site|
    where = "#{agency['key']}/#{site['key']}"
    pub = site['published']
    unless pub.is_a?(Hash)
      add.call('error', 'agency-unreachable', "#{where}: neither published here nor served at a live_url, so no reader can reach it") if site['live_url'].to_s.strip.empty?
      next
    end
    named = scopes.dig("pages/_#{pub['collection']}", 'department')
    add.call('error', 'department-scope', "#{where}: the `defaults:` scope for pages/_#{pub['collection']} sets department #{named.inspect}, and the registry says #{agency['department'].inspect}", '_config.yml') unless named == agency['department']
    add.call('error', 'agency-menu', "#{where}: #{pub['url']} is not in the menu", '_data/navigation/main.yml') unless menu.include?(pub['url'])
  end
end
departments.each_with_index do |desk, i|
  key = desk['key'].to_s
  add.call('error', 'department-key', "department #{i + 1} has no key") if key.empty?
  next if key.empty?
  add.call('error', 'department-key', "department #{key} is listed twice") if desk_keys.count(key) > 1
  %w[name beat icon].each { |f| add.call('error', 'department-field', "department #{key} has no #{f}") if desk[f].to_s.strip.empty? }
  add.call('error', 'department-skin', "department #{key}: #{desk['skin'].inspect} is not a skin of the theme (#{SKINS.join(', ')})") unless SKINS.include?(desk['skin'])
  add.call('error', 'department-empty', "department #{key} has no agencies") if agencies.none? { |a| a['department'] == key }
  ["pages/agencies/#{key}.md", "assets/css/agencies/#{key}.css", "assets/images/agencies/#{key}.svg"].each do |rel|
    add.call('error', 'department-file', "department #{key}: #{rel} is missing", rel) unless File.file?(File.join(LH::ROOT, rel))
  end
  add.call('error', 'department-menu', "department #{key}: /agencies/#{key}/ is not in the menu", '_data/navigation/main.yml') unless menu.include?("/agencies/#{key}/")
end

# The reader-facing guard: nothing under agencies/ reaches the apex site.
excluded = Array(config['exclude']).map { |e| e.to_s.sub(%r{/+\z}, '') }
unless excluded.include?('agencies') || child_dirs(AGENCIES_DIR).empty?
  add.call('error', 'agencies-built-into-apex',
           '`agencies` is not in _config.yml `exclude:`. GitHub Pages builds the whole repository, so every agency page would be published on lifehacker.dev by a build the CI overlay never reproduces. Restore the exclude; publishing an agency from here is its own reviewed change (docs/adr/0002-agencies.md).',
           '_config.yml')
end

exit LH.write('agencies', findings).zero? ? 0 : 1
