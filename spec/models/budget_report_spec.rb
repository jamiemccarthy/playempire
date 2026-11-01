# frozen_string_literal: true

require "rails_helper"

# R-121
RSpec.describe BudgetReport do
  # The lines of the budget reply recorded from a real game.
  def recorded_budget
    calls = JSON.parse(Rails.root.join("spec/fixtures/empire/replies/empire_commands/budget.json").read)["calls"]
    lines = calls.flat_map { |call| Array(call["posts"]) }.flat_map { |post| Array(post.dig("output", "lines")) }
    lines.map { |line| line["runs"].map { |run| run["text"] }.join }.join("\n")
  end

  # Made-up figures in the layout `budget` prints for a country with factories
  # and bars, which the recorded one doesn't have.
  def industrial_budget
    <<~TEXT
      Sector Type                     Production                          Cost
      park                            40 happy                             360
      enlistment center               25 mil                                75
      Unit maintenance                3 units                              410
      Military payroll                200 mil, 10 res                     1005
      Total expenses......................................................1850
      Income from taxes               5000 civs, 60 uws                  +1503
      Income from bars                20 bars                             +240
      Total income.......................................................+1743
      Balance forward                                                     9000
      Estimated delta                                                     -107
      Estimated new treasury..............................................8893
    TEXT
  end

  it "reads the recorded budget into expenses, income and the treasury" do
    report = described_class.parse(recorded_budget)

    expect(report.expenses).to eq([
      BudgetReport::Row.new(label: "Sector maintenance", detail: "2 sectors", amount: "120"),
      BudgetReport::Row.new(label: "Military payroll", detail: "110 mil, 0 res", amount: "550")
    ])
    expect(report.income).to eq([ BudgetReport::Row.new(label: "Taxes", detail: "2000 civs, 150 uws", amount: "+1015") ])
    expect([ report.total_expenses, report.total_income, report.balance, report.delta, report.new_treasury ])
      .to eq(%w[669 +1015 25000 +346 25346])
    expect(report.warnings).to be_empty
  end

  it "reads sector production rows and income from bars" do
    report = described_class.parse(industrial_budget)

    expect(report.expenses.first).to eq(BudgetReport::Row.new(label: "Park", detail: "40 happy", amount: "360"))
    expect(report.expenses.map(&:label)).to eq([ "Park", "Enlistment center", "Unit maintenance", "Military payroll" ])
    expect(report.income.map(&:label)).to eq(%w[Taxes Bars])
    expect(report.total_income).to eq("+1743")
  end

  it "keeps the warning budget prints when the country will go broke" do
    text = recorded_budget.sub("+346", "-26000").sub("25346", "-1000") +
           "\nAfter processing sectors, you will be broke!\nSectors will not produce, distribute, or deliver!\n"

    expect(described_class.parse(text).warnings).to eq([
      "After processing sectors, you will be broke!",
      "Sectors will not produce, distribute, or deliver!"
    ])
  end

  it "gives up on output that isn't budget's usual shape" do
    expect(described_class.parse("You are in sanctuary")).to be_nil
    expect(described_class.parse(recorded_budget.sub(/^Balance forward.*$/, ""))).to be_nil
    expect(described_class.parse("#{recorded_budget}\nSomething new\n")).to be_nil
  end
end
