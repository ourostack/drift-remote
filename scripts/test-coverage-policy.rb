#!/usr/bin/env ruby
# frozen_string_literal: true

require "minitest/autorun"
require_relative "coverage-policy"

class CoveragePolicyTest < Minitest::Test
  MODIFIED = "DriftRemote/Modified.swift"
  NEW_FILE = "DriftRemote/New.swift"

  def setup
    @manifest = {
      "schemaVersion" => 1,
      "mergeBase" => "base-sha",
      "sourceRevision" => "source-sha",
      "sources" => {
        MODIFIED => "modified-source-hash",
        NEW_FILE => "new-source-hash"
      },
      "results" => {
        "TestResults/a.xcresult" => "result-a-hash",
        "TestResults/b.xcresult" => "result-b-hash"
      },
      "exceptions" => {
        MODIFIED => {
          "noRegion" => [
            { "lines" => [2], "rationale" => "Declaration-only source line." }
          ],
          "zero" => [
            { "lines" => [3], "rationale" => "Framework-owned callback entry." }
          ]
        },
        NEW_FILE => {
          "noRegion" => [
            { "lines" => [2], "rationale" => "Declaration-only source line." }
          ],
          "zero" => []
        }
      }
    }

    @actual = {
      "mergeBase" => "base-sha",
      "sourceRevision" => "source-sha",
      "sourceHashes" => deep_copy(@manifest.fetch("sources")),
      "resultHashes" => deep_copy(@manifest.fetch("results")),
      "files" => {
        MODIFIED => {
          "status" => "M",
          "lineCount" => 3,
          "addedLines" => [1, 2, 3],
          "coverage" => {
            "1" => [1, 0],
            "2" => [nil, nil],
            "3" => [0, 0]
          }
        },
        NEW_FILE => {
          "status" => "A",
          "lineCount" => 3,
          "addedLines" => [1, 2, 3],
          "coverage" => {
            "1" => [2, 0],
            "2" => [nil, nil],
            "3" => [0, 4]
          }
        }
      }
    }
  end

  def test_accepts_exact_exhaustive_disjoint_partition
    report = DriftCoveragePolicy.validate!(manifest: @manifest, actual: @actual)

    assert_equal 6, report.fetch("addedLines")
    assert_equal 3, report.fetch("positiveLines")
    assert_equal 2, report.fetch("noRegionLines")
    assert_equal 1, report.fetch("allowedZeroLines")
    assert_equal({ NEW_FILE => 1.0 }, report.fetch("whollyNewCoverage"))
  end

  def test_rejects_unexpected_no_region_line
    @actual["files"][MODIFIED]["coverage"]["1"] = [nil, nil]

    assert_policy_error("Unexpected no-region lines")
  end

  def test_rejects_zero_hit_line_outside_exact_exception
    @actual["files"][MODIFIED]["coverage"]["1"] = [0, 0]

    assert_policy_error("Unexpected zero-hit lines")
  end

  def test_rejects_stale_source_hash
    @actual["sourceHashes"][MODIFIED] = "different-source-hash"

    assert_policy_error("Source hash mismatch")
  end

  def test_rejects_stale_result_hash
    @actual["resultHashes"]["TestResults/a.xcresult"] = "different-result-hash"

    assert_policy_error("Result hash mismatch")
  end

  def test_rejects_missing_result_hash
    @actual["resultHashes"].delete("TestResults/b.xcresult")

    assert_policy_error("Result identity paths mismatch")
  end

  def test_rejects_overlapping_partition_entries
    @manifest["exceptions"][MODIFIED]["zero"] << {
      "lines" => [2],
      "rationale" => "Invalid overlap fixture."
    }

    assert_policy_error("Exception partition overlaps")
  end

  def test_rejects_missing_partition_entry
    @manifest["exceptions"][MODIFIED]["noRegion"] = []

    assert_policy_error("Unexpected no-region lines")
  end

  def test_rejects_stale_exception
    @manifest["exceptions"][MODIFIED]["noRegion"] << {
      "lines" => [1],
      "rationale" => "Stale positive-line fixture."
    }

    assert_policy_error("Stale no-region exceptions")
  end

  def test_rejects_partial_wholly_new_file
    @actual["files"][NEW_FILE]["coverage"]["3"] = [0, 0]

    assert_policy_error("Wholly new production Swift file is not 1.0")
  end

  def test_rejects_missing_added_line_coverage_vector
    @actual["files"][MODIFIED]["coverage"].delete("1")

    assert_policy_error("Missing coverage vector")
  end

  def test_rejects_exception_without_rationale
    @manifest["exceptions"][MODIFIED]["zero"][0]["rationale"] = ""

    assert_policy_error("Exception rationale is required")
  end

  private

  def assert_policy_error(fragment)
    error = assert_raises(DriftCoveragePolicy::Violation) do
      DriftCoveragePolicy.validate!(manifest: @manifest, actual: @actual)
    end
    assert_includes error.message, fragment
  end

  def deep_copy(value)
    Marshal.load(Marshal.dump(value))
  end
end
