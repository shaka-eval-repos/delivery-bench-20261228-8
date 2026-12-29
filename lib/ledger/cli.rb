# frozen_string_literal: true

require 'json'
require_relative 'parser'
require_relative 'report'

module Ledger
  # Runs `ledger`. See docs/cli.md for the contract.
  class CLI
    USAGE = <<~TEXT
      Usage: ledger report [--account NAME] [--since DATE] [--until DATE] [--format text|json] FILE...

        --account NAME   Report only this account.
        --since DATE     Include entries on or after DATE (YYYY-MM-DD).
        --until DATE     Include entries on or before DATE (YYYY-MM-DD).
        --format text|json   Output text (default) or JSON with balances in cents.
    TEXT

    def initialize(arguments, out: $stdout, err: $stderr, input: $stdin)
      @arguments = arguments.dup
      @out = out
      @err = err
      @input = input
      @files = []
    end

    def run
      return help if @arguments.include?('--help')

      command = @arguments.shift
      raise Error, "unknown command: #{command}" unless command == 'report'

      parse_options
      raise Error, 'no files given' if @files.empty?

      report = Report.new(entries, @account)
      if @format == 'json'
        @out.puts JSON.generate(since: @since&.iso8601, until: @until&.iso8601, balances: report.balances)
      else
        @out.print report.to_text
      end
      0
    rescue Error => e
      @err.puts "ledger: #{e.message}"
      2
    end

    private

    def help
      @out.print USAGE
      0
    end

    def parse_options
      @format = 'text'
      until @arguments.empty?
        argument = @arguments.shift
        name, value = argument.split('=', 2)
        case name
        when '--account' then @account = option_value(name, value)
        when '--since' then @since = parse_date(option_value(name, value))
        when '--until' then @until = parse_date(option_value(name, value))
        when '--format'
          @format = option_value(name, value)
          raise Error, '--format must be text or json' unless %w[text json].include?(@format)
        when /\A--/ then raise Error, "unknown option: #{name}"
        else @files << argument
        end
      end

      raise Error, '--until precedes --since' if @since && @until && @until < @since
    end

    def option_value(name, value)
      value ||= @arguments.shift
      raise Error, "#{name} needs a value" if value.nil? || value.empty?

      value
    end

    def parse_date(value)
      return Date.iso8601(value) if /\A\d{4}-\d{2}-\d{2}\z/.match?(value)

      raise Error, 'expected a YYYY-MM-DD date'
    rescue Date::Error
      raise Error, 'invalid calendar date'
    end

    def entries
      rows = @files.flat_map { |file| Parser.parse(read(file), file) }
      range = @since..@until
      rows.select! { |row| range.cover?(row.date) } if @since || @until
      rows
    end

    def read(file)
      file == '-' ? @input.read : File.read(file)
    rescue SystemCallError
      raise Error, "cannot read #{file}"
    end
  end
end
