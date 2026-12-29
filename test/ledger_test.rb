# frozen_string_literal: true

require 'minitest/autorun'
require 'stringio'
require 'tempfile'
require_relative '../lib/ledger/cli'
require_relative '../lib/ledger/digest'

class LedgerTest < Minitest::Test
  CSV = "2026-01-05,rent,-900.00\n2026-01-31,sales,1200.50\n2026-02-01,sales,10.00\n"

  def ledger(*arguments, input: CSV)
    out = StringIO.new
    err = StringIO.new
    [Ledger::CLI.new(arguments, out:, err:, input: StringIO.new(input)).run, out.string, err.string]
  end

  def test_report
    assert_equal [0, "rent: -900.00\nsales: 1210.50\n", ''], ledger('report', '-')
  end

  def test_account_filter
    assert_equal [0, "rent: -900.00\n", ''], ledger('report', '-', '--account=rent')
  end

  def test_monthly_json_combines_files_and_stdin
    Tempfile.create do |file|
      file.write("2025-12-31,rent,5.00\n2026-01-01,sales,-0.01\n2026-01-12,fees,0.00\n")
      file.flush
      expected = %({"since":"2026-01-01","until":"2026-01-31","balances":{"rent":-90000,"sales":120049}}\n)
      assert_equal [0, expected, ''], ledger('report', '--since', '2026-01-01', file.path,
                                            '--until=2026-01-31', '-', '--format', 'json')
    end
  end

  def test_open_ranges_and_repeated_options
    assert_equal [0, "sales: 10.00\n", ''],
                 ledger('report', '-', '--since=2026-01-01', '--since=2026-02-01', '--format=json', '--format=text')
    assert_equal [0, %({"since":null,"until":"2026-01-31","balances":{"sales":120050}}\n), ''],
                 ledger('report', '--account=sales', '-', '--until', '2026-01-31', '--format=json')
    assert_equal [0, %({"since":null,"until":null,"balances":{}}\n), ''],
                 ledger('report', '-', '--format=json', input: "2024-02-29,a,1.00\n2024-02-29,a,-1.00\n")
  end

  def test_single_day_and_open_upper_bound
    input = "2024-02-29,a,0.01\n2024-03-01,a,0.02\n"
    assert_equal [0, "a: 0.01\n", ''],
                 ledger('report', '--since=2024-02-29', '--until=2024-02-29', '-', input:)
    assert_equal [0, %({"since":"2024-03-01","until":null,"balances":{"a":2}}\n), ''],
                 ledger('report', '--since=2024-03-01', '--format=json', '-', input:)
  end

  def test_repetition_does_not_hide_invalid_values
    assert_equal [2, '', "ledger: invalid calendar date\n"],
                 ledger('report', '--since=2026-02-29', '--since=2026-03-01', '-')
    assert_equal [2, '', "ledger: --format must be text or json\n"],
                 ledger('report', '--format=csv', '--format=json', '-')
  end

  def test_invalid_report_options
    [%w[--since 2026-02-29], %w[--until=2026-1-31], %w[--since=20260101],
     %w[--until=2026-01-01x], %w[--since=2026-02-01 --until=2026-01-31],
     %w[--format=csv], %w[--format], %w[--until], %w[--since]].each do |args|
      status, out, err = ledger('report', '-', *args)
      assert_equal [2, ''], [status, out], args.inspect
      refute_match(/unknown option/, err)
      assert_match(/\Aledger: .+\n\z/, err)
    end
  end

  def test_filtered_lines_are_still_checked
    assert_equal [2, '', "ledger: -:2: invalid entry\n"],
                 ledger('report', '--format=json', '--until=2026-01-31', '-',
                        input: "2026-01-01,a,1.00\n2026-02-01,b,bad\n")
  end

  def test_errors
    assert_equal [2, '', "ledger: unknown option: --nope\n"], ledger('report', '--nope', '-')
    assert_equal [2, '', "ledger: -:1: invalid entry\n"], ledger('report', '-', input: "2026-02-30,rent,1.00\n")
  end

  def test_digest
    assert_equal "Balances this week\n\nrent: -900.00\n", Ledger::Digest.body(CSV, 'rent')
  end
end
