# frozen_string_literal: true

require "set"

module DriftCoveragePolicy
  class Violation < StandardError; end

  module_function

  def validate!(manifest:, actual:)
    violation!("Unsupported coverage manifest schema") unless manifest["schemaVersion"] == 1
    exact_value!("Merge base", manifest.fetch("mergeBase"), actual.fetch("mergeBase"))
    exact_value!("Source revision", manifest.fetch("sourceRevision"), actual.fetch("sourceRevision"))
    exact_identities!("Source", manifest.fetch("sources"), actual.fetch("sourceHashes"))
    exact_identities!("Result", manifest.fetch("results"), actual.fetch("resultHashes"))

    files = actual.fetch("files")
    source_paths = manifest.fetch("sources").keys.to_set
    file_paths = files.keys.to_set
    violation!("Coverage file paths mismatch: expected #{format_set(source_paths)}, got #{format_set(file_paths)}") unless source_paths == file_paths

    exceptions = manifest.fetch("exceptions")
    exception_paths = exceptions.keys.to_set
    violation!("Exception file paths mismatch: expected #{format_set(file_paths)}, got #{format_set(exception_paths)}") unless exception_paths == file_paths

    result_count = manifest.fetch("results").length
    totals = {
      "addedLines" => 0,
      "positiveLines" => 0,
      "noRegionLines" => 0,
      "allowedZeroLines" => 0,
      "whollyNewCoverage" => {}
    }

    files.sort.each do |path, file|
      validate_file!(
        path: path,
        file: file,
        exception_spec: exceptions.fetch(path),
        result_count: result_count,
        totals: totals
      )
    end

    totals
  rescue KeyError => error
    violation!("Coverage policy field missing: #{error.message}")
  end

  def validate_file!(path:, file:, exception_spec:, result_count:, totals:)
    status = file.fetch("status")
    violation!("Invalid production Swift status for #{path}: #{status.inspect}") unless %w[A M].include?(status)

    line_count = file.fetch("lineCount")
    violation!("Invalid source line count for #{path}: #{line_count.inspect}") unless line_count.is_a?(Integer) && line_count.positive?

    coverage = file.fetch("coverage")
    expected_source_lines = (1..line_count).map(&:to_s).to_set
    actual_source_lines = coverage.keys.to_set
    missing_vectors = expected_source_lines - actual_source_lines
    extra_vectors = actual_source_lines - expected_source_lines
    unless missing_vectors.empty?
      violation!("Missing coverage vector for #{path}: #{format_numeric_strings(missing_vectors)}")
    end
    unless extra_vectors.empty?
      violation!("Out-of-range coverage vector for #{path}: #{format_numeric_strings(extra_vectors)}")
    end

    coverage.each do |line, vector|
      unless vector.is_a?(Array) && vector.length == result_count
        violation!("Coverage vector width mismatch for #{path}:#{line}")
      end
      unless vector.all? { |count| count.nil? || (count.is_a?(Integer) && count >= 0) }
        violation!("Invalid coverage count for #{path}:#{line}")
      end
    end

    added_lines = file.fetch("addedLines")
    unless added_lines.is_a?(Array) && added_lines.all? { |line| line.is_a?(Integer) && line.between?(1, line_count) }
      violation!("Invalid added-line set for #{path}")
    end
    violation!("Duplicate added lines for #{path}") unless added_lines.uniq.length == added_lines.length

    expected_no_region = exception_lines!(path, "noRegion", exception_spec.fetch("noRegion"))
    expected_zero = exception_lines!(path, "zero", exception_spec.fetch("zero"))
    overlap = expected_no_region & expected_zero
    violation!("Exception partition overlaps for #{path}: #{format_lines(overlap)}") unless overlap.empty?

    added_set = added_lines.to_set
    stale_partition = (expected_no_region | expected_zero) - added_set
    violation!("Exception lines are outside the added-line diff for #{path}: #{format_lines(stale_partition)}") unless stale_partition.empty?

    actual_no_region = Set.new
    actual_zero = Set.new
    actual_positive = Set.new

    added_lines.each do |line|
      vector = coverage.fetch(line.to_s)
      numeric = vector.compact
      if numeric.empty?
        actual_no_region << line
      elsif numeric.any?(&:positive?)
        actual_positive << line
      else
        actual_zero << line
      end
    end

    if status == "A"
      numeric_lines = coverage.each_with_object(Set.new) do |(line, vector), lines|
        lines << line.to_i unless vector.compact.empty?
      end
      positive_numeric_lines = coverage.each_with_object(Set.new) do |(line, vector), lines|
        lines << line.to_i if vector.compact.any?(&:positive?)
      end
      violation!("Wholly new production Swift file has no executable region: #{path}") if numeric_lines.empty?
      coverage_ratio = positive_numeric_lines.length.fdiv(numeric_lines.length)
      unless coverage_ratio == 1.0
        missed = numeric_lines - positive_numeric_lines
        violation!("Wholly new production Swift file is not 1.0: #{path}; zero-hit numeric lines #{format_lines(missed)}")
      end
      totals["whollyNewCoverage"][path] = coverage_ratio
    end

    compare_exception_partition!(path, "no-region", expected_no_region, actual_no_region)
    compare_exception_partition!(path, "zero-hit", expected_zero, actual_zero)

    classified = actual_no_region | actual_zero | actual_positive
    missing_partition = added_set - classified
    duplicate_count = actual_no_region.length + actual_zero.length + actual_positive.length
    unless missing_partition.empty? && classified == added_set && duplicate_count == added_set.length
      violation!("Added-line partition is not exhaustive and disjoint for #{path}: missing #{format_lines(missing_partition)}")
    end

    totals["addedLines"] += added_set.length
    totals["positiveLines"] += actual_positive.length
    totals["noRegionLines"] += actual_no_region.length
    totals["allowedZeroLines"] += actual_zero.length
  end
  private_class_method :validate_file!

  def exception_lines!(path, kind, entries)
    violation!("Exception entries must be an array for #{path} #{kind}") unless entries.is_a?(Array)
    lines = Set.new
    entries.each do |entry|
      rationale = entry.fetch("rationale")
      violation!("Exception rationale is required for #{path} #{kind}") unless rationale.is_a?(String) && !rationale.strip.empty?
      entry_lines = entry.fetch("lines")
      unless entry_lines.is_a?(Array) && !entry_lines.empty? && entry_lines.all? { |line| line.is_a?(Integer) && line.positive? }
        violation!("Invalid exception lines for #{path} #{kind}")
      end
      duplicates = lines & entry_lines.to_set
      violation!("Duplicate exception lines for #{path} #{kind}: #{format_lines(duplicates)}") unless duplicates.empty?
      lines.merge(entry_lines)
    rescue KeyError => error
      violation!("Malformed exception for #{path} #{kind}: #{error.message}")
    end
    lines
  end
  private_class_method :exception_lines!

  def compare_exception_partition!(path, label, expected, actual)
    unexpected = actual - expected
    stale = expected - actual
    unless unexpected.empty?
      prefix = label == "no-region" ? "Unexpected no-region lines" : "Unexpected zero-hit lines"
      violation!("#{prefix} for #{path}: #{format_lines(unexpected)}")
    end
    unless stale.empty?
      prefix = label == "no-region" ? "Stale no-region exceptions" : "Stale zero-hit exceptions"
      violation!("#{prefix} for #{path}: #{format_lines(stale)}")
    end
  end
  private_class_method :compare_exception_partition!

  def exact_value!(label, expected, actual)
    violation!("#{label} mismatch: expected #{expected.inspect}, got #{actual.inspect}") unless expected == actual
  end
  private_class_method :exact_value!

  def exact_identities!(label, expected, actual)
    expected_paths = expected.keys.to_set
    actual_paths = actual.keys.to_set
    unless expected_paths == actual_paths
      violation!("#{label} identity paths mismatch: expected #{format_set(expected_paths)}, got #{format_set(actual_paths)}")
    end
    expected.sort.each do |path, expected_hash|
      actual_hash = actual.fetch(path)
      violation!("#{label} hash mismatch for #{path}: expected #{expected_hash}, got #{actual_hash}") unless expected_hash == actual_hash
    end
  end
  private_class_method :exact_identities!

  def format_lines(lines)
    lines.to_a.sort.join(",")
  end
  private_class_method :format_lines

  def format_numeric_strings(lines)
    lines.to_a.map(&:to_i).sort.join(",")
  end
  private_class_method :format_numeric_strings

  def format_set(values)
    values.to_a.sort.join(",")
  end
  private_class_method :format_set

  def violation!(message)
    raise Violation, message
  end
  private_class_method :violation!
end
