#!/usr/bin/env ruby
# frozen_string_literal: true

require "digest"
require "json"
require "open3"
require "pathname"
require "set"
require_relative "coverage-policy"

REPO_ROOT = Pathname.new(__dir__).parent.realpath
MANIFEST_PATH = REPO_ROOT.join("scripts", "coverage-policy.json")

def run!(*command)
  output, error, status = Open3.capture3(*command, chdir: REPO_ROOT.to_s)
  abort("#{command.join(' ')} failed:\n#{error}") unless status.success?
  output
end

def production_swift_path?(path)
  path.start_with?("DriftRemote/") && path.end_with?(".swift") && REPO_ROOT.join(path).file?
end

def added_lines_since(base, revision)
  lines_by_file = Hash.new { |files, path| files[path] = Set.new }
  current_file = nil
  diff = run!("git", "diff", "--unified=0", "--no-color", "#{base}..#{revision}", "--", "*.swift")

  diff.each_line do |line|
    if (match = line.match(%r{^\+\+\+ b/(.+)$}))
      current_file = match[1]
    elsif line.start_with?("+++ /dev/null")
      current_file = nil
    elsif current_file && (match = line.match(/^@@ -\d+(?:,\d+)? \+(\d+)(?:,(\d+))? @@/))
      start = match[1].to_i
      count = match[2] ? match[2].to_i : 1
      count.times { |offset| lines_by_file[current_file] << start + offset }
    end
  end

  lines_by_file.select { |path, _| production_swift_path?(path) }
end

def production_statuses(base, revision)
  run!("git", "diff", "--name-status", "--diff-filter=AM", "#{base}..#{revision}", "--", "*.swift")
    .each_line
    .each_with_object({}) do |line, statuses|
      status, path = line.chomp.split("\t", 2)
      statuses[path] = status if path && production_swift_path?(path)
    end
end

def coverage_counts(source, result)
  output = run!("xcrun", "xccov", "view", "--archive", "--file", source.to_s, result.to_s)
  counts = {}
  output.each_line do |line|
    match = line.match(/^\s*(\d+):\s+(\*|\d+)(?:\s|$)/)
    next unless match

    source_line = match[1].to_i
    abort("Duplicate xccov source line for #{source} in #{result}: #{source_line}") if counts.key?(source_line)
    counts[source_line] = match[2] == "*" ? nil : match[2].to_i
  end

  line_count = source.readlines.length
  expected = (1..line_count).to_set
  actual = counts.keys.to_set
  missing = expected - actual
  extra = actual - expected
  abort("xccov emitted out-of-range source lines for #{source} in #{result}: #{extra.to_a.sort.join(',')}") unless extra.empty?
  missing.each { |line| counts[line] = nil }
  counts
end

def sha256_file(path)
  Digest::SHA256.file(path).hexdigest
end

def content_tree_sha256(path)
  files = Dir.glob(path.join("**", "*").to_s, File::FNM_DOTMATCH)
    .map { |entry| Pathname.new(entry) }
    .select(&:file?)
    .sort_by { |entry| entry.relative_path_from(path).to_s }
  abort("Coverage result package is empty: #{path}") if files.empty?

  identity_manifest = files.map do |entry|
    relative = entry.relative_path_from(path).to_s
    "#{relative}\0#{sha256_file(entry)}\n"
  end.join
  Digest::SHA256.hexdigest(identity_manifest)
end

def safe_repo_path(relative)
  path = Pathname.new(relative)
  abort("Coverage manifest path must be relative: #{relative}") if path.absolute?
  clean = path.cleanpath
  abort("Coverage manifest path escapes the repository: #{relative}") if clean.to_s == ".." || clean.to_s.start_with?("../")
  REPO_ROOT.join(clean)
end

def parse_manifest
  abort("Missing coverage policy manifest: #{MANIFEST_PATH}") unless MANIFEST_PATH.file?
  JSON.parse(MANIFEST_PATH.read)
rescue JSON::ParserError => error
  abort("Invalid coverage policy manifest: #{error.message}")
end

def validate_scope_only!
  base_ref = ENV.fetch("DRIFT_COVERAGE_BASE", "origin/main")
  merge_base = run!("git", "merge-base", base_ref, "HEAD").strip
  added = added_lines_since(merge_base, "HEAD")
  scope_name = ENV["DRIFT_COVERAGE_SCOPE"]
  explicit_paths = ENV["DRIFT_COVERAGE_PATHS"]
  abort("DRIFT_COVERAGE_SCOPE and DRIFT_COVERAGE_PATHS are mutually exclusive") if scope_name && explicit_paths

  requested_paths = if scope_name
    abort("Invalid coverage scope: #{scope_name}") unless scope_name.match?(/\A[a-z0-9_-]+\z/)
    scope_manifest = REPO_ROOT.join("scripts", "coverage-scopes", "#{scope_name}.txt")
    abort("Unknown coverage scope: #{scope_name}") unless scope_manifest.file?
    entries = scope_manifest.readlines(chomp: true).map(&:strip).reject { |line| line.empty? || line.start_with?("#") }
    abort("Empty coverage scope: #{scope_name}") if entries.empty?
    abort("Duplicate paths in coverage scope: #{scope_name}") unless entries.uniq.length == entries.length
    entries.to_set
  elsif explicit_paths
    explicit_paths.split(":").reject(&:empty?).to_set
  end

  abort("Coverage scope or explicit paths are required for scope-only validation") unless requested_paths
  unknown_paths = requested_paths.reject { |path| REPO_ROOT.join(path).file? }
  abort("Unknown coverage paths: #{unknown_paths.to_a.sort.join(', ')}") unless unknown_paths.empty?
  absent_paths = requested_paths - added.keys.to_set
  abort("Coverage paths absent from diff: #{absent_paths.to_a.sort.join(', ')}") unless absent_paths.empty?
  label = scope_name || "explicit"
  puts "PASS: coverage scope #{label} resolved #{requested_paths.length} changed paths"
end

def collect_actual(manifest)
  merge_base = manifest.fetch("mergeBase")
  source_revision = manifest.fetch("sourceRevision")
  unless system("git", "merge-base", "--is-ancestor", source_revision, "HEAD", chdir: REPO_ROOT.to_s, out: File::NULL, err: File::NULL)
    abort("Coverage source revision is not an ancestor of HEAD: #{source_revision}")
  end

  actual_merge_base = run!("git", "merge-base", "origin/main", source_revision).strip
  abort("Coverage merge base drifted: expected #{merge_base}, got #{actual_merge_base}") unless actual_merge_base == merge_base

  swift_drift = run!("git", "diff", "--name-only", source_revision, "--", "*.swift")
    .each_line
    .map(&:strip)
    .select { |path| path.start_with?("DriftRemote/") }
  abort("Production Swift changed after bound source revision: #{swift_drift.join(', ')}") unless swift_drift.empty?

  added = added_lines_since(merge_base, source_revision)
  statuses = production_statuses(merge_base, source_revision)
  abort("No added production Swift lines found since #{merge_base}") if added.empty?
  unless added.keys.to_set == statuses.keys.to_set
    abort("Production Swift diff/status paths disagree: added=#{added.keys.sort.join(',')} status=#{statuses.keys.sort.join(',')}")
  end

  result_paths = manifest.fetch("results").keys
  abort("Coverage manifest has no bound results") if result_paths.empty?
  results = result_paths.to_h do |relative|
    absolute = safe_repo_path(relative)
    abort("Missing coverage result package: #{relative}") unless absolute.directory?
    [relative, absolute]
  end

  source_hashes = added.keys.sort.to_h do |relative|
    [relative, sha256_file(REPO_ROOT.join(relative))]
  end
  result_hashes = results.to_h do |relative, absolute|
    [relative, content_tree_sha256(absolute)]
  end

  files = added.keys.sort.to_h do |relative|
    source = REPO_ROOT.join(relative)
    per_result = results.values.map { |result| coverage_counts(source, result) }
    line_count = source.readlines.length
    coverage = (1..line_count).to_h do |line|
      [line.to_s, per_result.map { |counts| counts.fetch(line) }]
    end
    [
      relative,
      {
        "status" => statuses.fetch(relative),
        "lineCount" => line_count,
        "addedLines" => added.fetch(relative).to_a.sort,
        "coverage" => coverage
      }
    ]
  end

  {
    "mergeBase" => actual_merge_base,
    "sourceRevision" => source_revision,
    "sourceHashes" => source_hashes,
    "resultHashes" => result_hashes,
    "files" => files
  }
end

def proposed_manifest(manifest, actual)
  exceptions = actual.fetch("files").to_h do |path, file|
    no_region = []
    zero = []
    file.fetch("addedLines").each do |line|
      numeric = file.fetch("coverage").fetch(line.to_s).compact
      no_region << line if numeric.empty?
      zero << line if !numeric.empty? && numeric.none?(&:positive?)
    end
    spec = { "noRegion" => [], "zero" => [] }
    unless no_region.empty?
      spec["noRegion"] << {
        "lines" => no_region,
        "rationale" => "No numeric app-target xccov region exists in any bound result; exact declaration/structural lines reviewed at the bound source revision."
      }
    end
    unless zero.empty?
      spec["zero"] << {
        "lines" => zero,
        "rationale" => "REVIEW REQUIRED: replace with an exact framework/compiler ownership rationale before committing."
      }
    end
    [path, spec]
  end

  {
    "schemaVersion" => 1,
    "mergeBase" => actual.fetch("mergeBase"),
    "sourceRevision" => actual.fetch("sourceRevision"),
    "sources" => actual.fetch("sourceHashes"),
    "results" => actual.fetch("resultHashes"),
    "exceptions" => exceptions
  }
end

begin
  Dir.chdir(REPO_ROOT)

  if ENV["DRIFT_COVERAGE_VALIDATE_SCOPE_ONLY"] == "1"
    validate_scope_only!
    exit
  end

  abort("Coverage base/result overrides are disabled for the bound final oracle") if ENV["DRIFT_COVERAGE_BASE"] || ENV["DRIFT_COVERAGE_RESULTS"]
  abort("Partial coverage scopes are validation-only and cannot produce a final verdict") if ENV["DRIFT_COVERAGE_SCOPE"] || ENV["DRIFT_COVERAGE_PATHS"]

  manifest = parse_manifest
  actual = collect_actual(manifest)

  if ENV["DRIFT_COVERAGE_PROPOSE"] == "1"
    warn "PROPOSAL ONLY: review every exception rationale; this is not a coverage verdict."
    puts JSON.pretty_generate(proposed_manifest(manifest, actual))
    exit 2
  end

  report = DriftCoveragePolicy.validate!(manifest: manifest, actual: actual)
  if ENV["DRIFT_COVERAGE_VERBOSE"] == "1"
    puts "Bound result columns: #{manifest.fetch('results').keys.join(' | ')}"
    actual.fetch("files").sort.each do |path, file|
      file.fetch("addedLines").each do |line|
        vector = file.fetch("coverage").fetch(line.to_s)
        numeric = vector.compact
        classification = if numeric.empty?
          "no-region"
        elsif numeric.any?(&:positive?)
          "positive"
        else
          "allowed-zero"
        end
        rendered = vector.map { |count| count.nil? ? "_" : count }.join("/")
        puts "#{path}:#{line} #{classification} #{rendered}"
      end
    end
  end
  actual.fetch("files").sort.each do |path, file|
    added = file.fetch("addedLines")
    vectors = file.fetch("coverage")
    positive = added.count { |line| vectors.fetch(line.to_s).compact.any?(&:positive?) }
    no_region = added.count { |line| vectors.fetch(line.to_s).compact.empty? }
    zero = added.length - positive - no_region
    suffix = file.fetch("status") == "A" ? " new-file=1.0" : ""
    puts format("%-60s positive=%-4d no-region=%-4d allowed-zero=%-3d%s", path, positive, no_region, zero, suffix)
  end

  puts "PASS: exhaustive disjoint partition for #{report.fetch('addedLines')} added production Swift lines"
  puts "PASS: #{report.fetch('positiveLines')} direct-positive, #{report.fetch('noRegionLines')} exact no-region, #{report.fetch('allowedZeroLines')} exact allowed-zero"
  puts "PASS: every wholly new production Swift file has union line coverage exactly 1.0"
  puts "PASS: source revision, merge base, source hashes, and #{manifest.fetch('results').length} complete xcresult content trees match the committed manifest"
rescue DriftCoveragePolicy::Violation => error
  abort(error.message)
end
