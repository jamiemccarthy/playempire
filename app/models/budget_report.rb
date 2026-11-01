# frozen_string_literal: true

# The rows of one `budget` output, read only to lay them out in the narrow
# budget pane (R-121). Nothing here is stored or acted on (D-17); when any
# line isn't one budget prints, `parse` returns nil and the pane shows
# Empire's text as printed.
#
# The shapes come from empserver's src/lib/commands/budg.c. The gateway
# expands Empire's tabs into spaces, and every column budget prints is
# followed by at least two of them, so two spaces (or a tab) end a column.
class BudgetReport
  Row = Data.define(:label, :detail, :amount)

  HEADER = /\ASector Type\s+Production\s+Cost\z/
  DOTTED_TOTAL = /\A(Total expenses|Total income|Estimated new treasury)\.*\s*([+-]?\d+)\z/
  SPACED_TOTAL = /\A(Balance forward|Estimated delta)\s+([+-]?\d+)\z/
  ROW = /\A(\S.*?)(?:\t|\s{2,})\s*(?:(\S.*?)\s+)?([+-]?\d+)\z/
  BROKE = [
    "After processing sectors, you will be broke!",
    "Sectors will not produce, distribute, or deliver!"
  ].freeze
  INCOME_PREFIX = "Income from "

  attr_reader :expenses, :income, :totals, :warnings

  def self.parse(text)
    report = new
    text.to_s.each_line { |line| return nil unless report.add(line.strip) }
    report.complete? ? report : nil
  end

  def initialize
    @expenses = []
    @income = []
    @totals = {}
    @warnings = []
  end

  def total_expenses = totals["Total expenses"]
  def total_income = totals["Total income"]
  def balance = totals["Balance forward"]
  def delta = totals["Estimated delta"]
  def new_treasury = totals["Estimated new treasury"]

  # Reads one stripped line; false when it is nothing budget prints.
  def add(line)
    return true if line.empty? || line.match?(HEADER)
    return @warnings << line if BROKE.include?(line)

    if (match = line.match(DOTTED_TOTAL) || line.match(SPACED_TOTAL))
      @totals[match[1]] = match[2]
    elsif (match = line.match(ROW)) && total_income.nil?
      add_row(*match.captures)
    else
      return false
    end
    true
  end

  def complete?
    [ total_expenses, total_income, balance, delta, new_treasury ].all?
  end

  private

  # Rows before "Total expenses" are costs; rows after it are income, whose
  # "Income from " the pane's Income heading already says.
  def add_row(label, detail, amount)
    if total_expenses.nil?
      @expenses << Row.new(label: label.upcase_first, detail: detail, amount: amount)
    else
      @income << Row.new(label: label.delete_prefix(INCOME_PREFIX).upcase_first, detail: detail, amount: amount)
    end
  end
end
