#!/usr/bin/env ruby
# frozen_string_literal: true

# Generates news posts (in _posts/) from the GitHub releases of related projects.
#
#   ruby tools/release_news.rb              # write new posts
#   ruby tools/release_news.rb --dry-run    # show what would be written
#   ruby tools/release_news.rb --backfill 25
#
# The first time a repository is seen, the most recent `--backfill` releases
# become posts. Every run records the newest release it saw for each repository
# in tools/release_news_state.json, and later runs only create posts for
# releases published after that. See tools/README.md for details.
#
# Uses only the Ruby standard library. Set GITHUB_TOKEN to avoid the low rate
# limit on anonymous GitHub API requests.

require 'json'
require 'net/http'
require 'optparse'
require 'time'
require 'uri'
require 'yaml'

module ReleaseNews
  # Short name (used in the post title) => GitHub repository.
  REPOS = {
    'Snap!' => 'jmoenig/Snap',
    'BJC Curriculum' => 'bjc-edc/bjc-r',
    'Snap! Community' => 'snap-cloud/snapCloud',
    'Snap! Manual' => 'snap-cloud/manual'
  }.freeze

  # Extra link added to the end of every post for a repository:
  # GitHub repository => [link text, URL]. Opens in a new window.
  MORE_LINKS = {
    'bjc-edc/bjc-r' => ['View all development updates',
                        'https://bjc.edc.org/bjc-r/cur/updates.html?course=bjc4nyc_teacher.html']
  }.freeze

  # Sections of the release notes (matched by heading) that are too technical
  # for a news post, e.g. GitHub's auto-generated list of pull requests. The
  # heading and everything under it is left out.
  EXCLUDED_SECTIONS = [
    /\Awhat.?s changed\z/,
    /\Apr (?:change ?lo(?:n?g|ng)|log)\z/,
    /\Anew contributors\z/
  ].freeze
  # Lines that are always removed, e.g. "**Full Changelog**: https://github.com/.../compare/a...b"
  EXCLUDED_LINES = [/\A[\s>*_-]*full change ?log\b/i].freeze

  REPO_ROOT = File.expand_path('..', __dir__)
  POSTS_DIR = File.join(REPO_ROOT, '_posts')
  STATE_FILE = File.join(__dir__, 'release_news_state.json')
  DEFAULT_BACKFILL = 10
  PER_PAGE = 100

  # Titles that are nothing but a date/time (e.g. the automated snapCloud
  # releases named "2026-12-20T00-35-36") say nothing useful, so they're skipped.
  TIMESTAMP_TITLE = /
    \A v? (?:
      \d{4}[-._]?\d{2}[-._]?\d{2}                          # date
      (?: [T\s_-]* \d{2}[-:.]?\d{2} (?:[-:.]?\d{2})? (?:\.\d+)? )?   # time
      \s* (?: Z | UTC | [+-]\d{2}:?\d{2} )?                # zone
      | \d{9,14}                                           # epoch-ish
    ) \z
  /xi

  Release = Struct.new(:id, :title, :tag, :body, :url, :published_at, :draft, keyword_init: true)

  # Minimal GitHub REST client for listing a repository's releases.
  class GitHub
    def initialize(token: ENV['GITHUB_TOKEN'] || ENV.fetch('GH_TOKEN', nil))
      @token = token.to_s.empty? ? nil : token
    end

    # Yields one page (Array<Release>) at a time, newest first.
    def each_release_page(repo)
      page = 1
      loop do
        data = get("/repos/#{repo}/releases?per_page=#{PER_PAGE}&page=#{page}")
        break if data.empty?

        yield data.map { |raw| parse(raw) }
        break if data.size < PER_PAGE

        page += 1
      end
    end

    private

    def parse(raw)
      name = raw['name'].to_s.strip
      Release.new(
        id: raw['id'],
        # GitHub shows the tag as the title when a release has no name.
        title: name.empty? ? raw['tag_name'].to_s.strip : name,
        tag: raw['tag_name'].to_s,
        body: raw['body'].to_s,
        url: raw['html_url'],
        published_at: raw['published_at'] && Time.parse(raw['published_at']).utc,
        draft: raw['draft']
      )
    end

    def get(path)
      uri = URI("https://api.github.com#{path}")
      request = Net::HTTP::Get.new(uri)
      request['Accept'] = 'application/vnd.github+json'
      request['X-GitHub-Api-Version'] = '2022-11-28'
      request['User-Agent'] = 'release-news-script'
      request['Authorization'] = "Bearer #{@token}" if @token
      response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 15, read_timeout: 30) do |http|
        http.request(request)
      end
      unless response.is_a?(Net::HTTPSuccess)
        raise "GitHub API #{response.code} for #{uri}: #{response.body.to_s[0, 300]}"
      end

      JSON.parse(response.body)
    end
  end

  # Turns GitHub-flavored release notes into Markdown that renders well (and
  # accessibly) inside a Jekyll post.
  module Body
    FENCE = /\A\s{0,3}(`{3,}|~{3,})/
    HEADING = /\A\s{0,3}(\#{1,6})(?:[ \t]+(.*?))?[ \t]*#*[ \t]*\z/
    ISSUE_URL = %r{\Ahttps://github\.com/([\w.-]+/[\w.-]+)/(?:pull|issues)/(\d+)/?\z}
    COMPARE_URL = %r{\Ahttps://github\.com/[\w.-]+/[\w.-]+/compare/([^/?#]+)\z}
    # One pass over each line so that nothing is linked twice. Existing links,
    # images, and autolinks are matched first and left untouched.
    INLINE = %r{
      (?<keep>`[^`]*` | !?\[[^\]]*\]\([^)]*\) | <https?://[^>]*> | <[a-zA-Z/][^>]*>)
      | (?<url>https?://[^\s<>\[\]"']+)
      | (?<![\w/@.])@(?<user>[a-zA-Z\d](?:[a-zA-Z\d-]{0,38}))(?<bot>\[bot\])?(?![\w@])
      | (?<![\w&/\#])\#(?<issue>\d+)\b
    }x

    module_function

    def render(markdown, repo:)
      lines = normalize_headings(strip_technical(markdown).split("\n"))
      text = each_prose_line(lines) { |line| linkify(line, repo) }.join("\n")
      # kramdown (unlike GitHub) needs a blank line around a heading.
      text = text.gsub(/\n*^(\u0000)(.*)$\n*/) { "\n\n#{Regexp.last_match(2)}\n\n" }.strip
      # Release notes are not Liquid templates.
      text = "{% raw %}\n#{text.gsub(/\{%-?\s*endraw\s*-?%\}/, '')}\n{% endraw %}" if text.match?(/\{\{|\{%/)
      text
    end

    # Removes the EXCLUDED_SECTIONS and EXCLUDED_LINES. A section runs from
    # its heading up to the next heading of the same or a higher level.
    def strip_technical(markdown)
      skipping = nil
      fence = nil
      kept = markdown.gsub(/\r\n?/, "\n").split("\n").select do |line|
        if fence
          fence = nil if line.match?(/\A\s{0,3}#{Regexp.escape(fence)}+\s*\z/)
        elsif (match = line.match(FENCE))
          fence = match[1]
        elsif (match = line.match(HEADING))
          level = match[1].length
          skipping = nil if skipping && level <= skipping
          skipping ||= level if excluded_section?(match[2])
        elsif skipping.nil? && EXCLUDED_LINES.any? { |pattern| line.match?(pattern) }
          next false
        end
        skipping.nil?
      end
      kept.join("\n").strip
    end

    def excluded_section?(heading)
      name = heading.to_s.downcase.tr('’', "'").gsub(/[^a-z0-9' ]+/, ' ').squeeze(' ').strip
      EXCLUDED_SECTIONS.any? { |pattern| name.match?(pattern) }
    end

    # Yields every line that is not inside a fenced code block.
    def each_prose_line(lines)
      fence = nil
      lines.map do |line|
        if fence
          fence = nil if line.match?(/\A\s{0,3}#{Regexp.escape(fence)}+\s*\z/)
          line
        elsif (match = line.match(FENCE))
          fence = match[1]
          line
        else
          yield line
        end
      end
    end

    # The post layout owns the <h1>, so release headings are re-leveled to
    # start at <h2> and never skip a level (an accessibility requirement the
    # site's specs enforce). Empty headings are dropped.
    def normalize_headings(lines)
      stack = []
      each_prose_line(lines) do |line|
        match = line.match(HEADING)
        next line unless match
        next nil if match[2].to_s.strip.empty?

        level = match[1].length
        stack.pop while stack.any? && stack.last >= level
        stack.push(level)
        # The NUL marks the line as a heading for `render`; see there.
        "\u0000#{'#' * [stack.size + 1, 6].min} #{match[2].strip}"
      end.compact
    end

    # kramdown doesn't auto-link bare URLs, @mentions, or #123 references the
    # way GitHub does.
    def linkify(line, repo)
      return line if line.match?(/\A(?: {4}|\t)/) && !line.match?(/\A\s*(?:[-*+]|\d+[.)])\s/)

      line.gsub(INLINE) do
        match = Regexp.last_match
        if match[:keep] then match[:keep]
        elsif match[:url] then link_url(match[:url], repo)
        elsif match[:user] then link_user(match[:user], match[:bot])
        else "[##{match[:issue]}](https://github.com/#{repo}/issues/#{match[:issue]})"
        end
      end
    end

    def link_url(raw, repo)
      url = raw.sub(/[.,;:!?)*_]+\z/, '')
      # Keep a closing paren that belongs to the URL, e.g. wiki/Foo_(bar)
      url += ')' if raw[url.length] == ')' && url.count('(') > url.count(')')
      trailing = raw[url.length..]
      label =
        if (match = url.match(ISSUE_URL))
          match[1].casecmp?(repo) ? "##{match[2]}" : "#{match[1]}##{match[2]}"
        elsif (match = url.match(COMPARE_URL))
          match[1]
        end
      (label ? "[#{label}](#{url})" : "<#{url}>") + trailing
    end

    def link_user(user, bot)
      # Bots have no profile page; escape the brackets so they stay literal.
      return "@#{user}\\[bot\\]" if bot

      "[@#{user}](https://github.com/#{user})"
    end
  end

  # Builds the Jekyll post for one release.
  class Post
    attr_reader :short_name, :repo, :release

    def initialize(short_name, repo, release)
      @short_name = short_name
      @repo = repo
      @release = release
    end

    def title
      "#{short_name} Update: #{release.title}"
    end

    def filename
      date = release.published_at.strftime('%Y-%m-%d')
      "#{date}-#{slug(short_name)}-#{slug(release.tag.empty? ? release.title : release.tag)}.md"
    end

    def path
      File.join(POSTS_DIR, filename)
    end

    def to_s
      front_matter = {
        'layout' => 'post',
        'title' => title,
        'date' => release.published_at.strftime('%Y-%m-%d %H:%M:%S +0000'),
        'category' => 'news',
        'tags' => 'release',
        # Where this post came from. (Posts are generated once and never
        # overwritten, so it's safe to edit them by hand.)
        'release_project' => short_name,
        'release_repo' => repo,
        'release_tag' => release.tag,
        'release_url' => release.url
      }
      sections = [intro, '**Release notes:**', Body.render(release.body, repo: repo), more_link].compact
      "#{front_matter.to_yaml}---\n\n#{sections.join("\n\n")}\n"
    end

    private

    # The first paragraph is what Jekyll uses as the post excerpt on the
    # Announcements page, so keep it short rather than the full release notes.
    def intro
      date = release.published_at.strftime('%B %-d, %Y')
      "A new [#{escape(short_name)}](https://github.com/#{repo}) release, " \
        "[#{escape(release.title)}](#{release.url}), was published on #{date}."
    end

    def more_link
      text, url = MORE_LINKS[repo]
      text && "[#{escape(text)}](#{url}){:target=\"_blank\" rel=\"noopener\"}"
    end

    def escape(text)
      text.gsub(/([\\\[\]*_`<>{}|])/) { "\\#{Regexp.last_match(1)}" }
    end

    def slug(text)
      text.downcase.gsub(/[^a-z0-9]+/, '-').gsub(/\A-+|-+\z/, '')
    end
  end

  # Decides which releases become posts, writes them, and tracks progress.
  class Generator
    def initialize(backfill: DEFAULT_BACKFILL, dry_run: false, github: GitHub.new, out: $stdout)
      @backfill = backfill
      @dry_run = dry_run
      @github = github
      @out = out
      @state = load_state
    end

    def run
      written = REPOS.sum { |short_name, repo| process(short_name, repo) }
      save_state unless @dry_run
      @out.puts "#{@dry_run ? 'Would write' : 'Wrote'} #{written} post(s)."
      written
    end

    private

    def process(short_name, repo)
      last_seen = @state.dig(repo, 'last_published_at')
      cutoff = last_seen && Time.parse(last_seen).utc
      releases = cutoff ? releases_since(repo, cutoff) : latest_releases(repo)
      @out.puts "#{short_name} (#{repo}): #{cutoff ? "new since #{cutoff.iso8601}" : "backfilling up to #{@backfill}"}"

      newest = releases.map(&:published_at).max
      @state[repo] = { 'last_published_at' => newest.iso8601 } if newest && (cutoff.nil? || newest > cutoff)

      candidates = releases.select { |release| publishable?(release) }
      candidates = candidates.max_by(@backfill, &:published_at) unless cutoff
      candidates.sort_by(&:published_at).count { |release| write(Post.new(short_name, repo, release)) }
    end

    # Every published release newer than the cutoff. Releases are listed newest
    # first, so stop paging once a whole page predates it.
    def releases_since(repo, cutoff)
      found = []
      @github.each_release_page(repo) do |page|
        fresh = published(page).select { |release| release.published_at > cutoff }
        found.concat(fresh)
        break if fresh.empty?
      end
      found
    end

    # First run for a repository: page until there are enough releases worth
    # posting (or there are no more releases).
    def latest_releases(repo)
      found = []
      @github.each_release_page(repo) do |page|
        found.concat(published(page))
        break if found.count { |release| publishable?(release) } >= @backfill
      end
      found
    end

    def published(releases)
      releases.reject { |release| release.draft || release.published_at.nil? }
    end

    def publishable?(release)
      # "No text" is judged after the technical sections are removed, so a
      # release that is only a list of pull requests doesn't become a post.
      !Body.strip_technical(release.body).empty? && !release.title.match?(TIMESTAMP_TITLE)
    end

    def write(post)
      if File.exist?(post.path)
        @out.puts "  exists  #{post.filename}"
        return false
      end
      @out.puts "  #{@dry_run ? 'would add' : 'added'}   #{post.filename} — #{post.title}"
      File.write(post.path, post.to_s) unless @dry_run
      true
    end

    def load_state
      File.exist?(STATE_FILE) ? JSON.parse(File.read(STATE_FILE)) : {}
    end

    def save_state
      File.write(STATE_FILE, "#{JSON.pretty_generate(@state.sort.to_h)}\n")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  options = {}
  OptionParser.new do |parser|
    parser.banner = 'Usage: ruby tools/release_news.rb [options]'
    parser.on('--backfill N', Integer,
              "Posts to create the first time a repo is seen (default #{ReleaseNews::DEFAULT_BACKFILL})") do |count|
      options[:backfill] = count
    end
    parser.on('--dry-run', "List the posts that would be created, but don't write anything") do
      options[:dry_run] = true
    end
  end.parse!

  ReleaseNews::Generator.new(**options).run
end
