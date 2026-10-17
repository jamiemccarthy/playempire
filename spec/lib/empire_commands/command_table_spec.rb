# frozen_string_literal: true

require "rails_helper"

require_relative "../../../lib/empire_commands/command_table"
require_relative "../../../lib/empire_commands/empmod_parser"

# R-57
RSpec.describe EmpireCommands::CommandTable do
  # A copy of src/lib/player/empmod.c, written by `bin/rails
  # command_table:generate` alongside the table it generates.
  def source = Rails.root.join("spec/fixtures/empserver/empmod.c").read
  def table_path = Rails.root.join("lib/empire_commands/command_table.rb")

  def table_commit
    table_path.read[/^# Upstream commit: (\h{40})$/, 1]
  end

  it "is exactly what the generator produces from the copied source" do
    commands = EmpireCommands::EmpmodParser.new(source).parse

    expect(EmpireCommands::EmpmodParser.generate_ruby(commands, table_commit)).to eq(table_path.read)
  end

  it "was generated from the same commit as the server image the app deploys" do
    deploy = YAML.load_file(Rails.root.join("config/deploy.yml"), aliases: true)
    images = deploy.fetch("accessories").values.filter_map { |accessory| accessory["image"] }
    empserver_image = images.find { |image| image.include?("/empserver:") }

    expect(table_commit).not_to be_nil
    expect(empserver_image).to end_with(":sha-#{table_commit}")
  end

  it "holds one command per entry in the source's command array" do
    entry_count = source.lines.count { |line| line.start_with?('    {"') }

    expect(entry_count).to eq(183)
    expect(described_class::ALL.size).to eq(entry_count)
    expect(described_class::ALL.map(&:name).uniq.size).to eq(entry_count)
  end

  it "keeps each command's form, cost, modifier flag and permit bits" do
    by_name = described_class::ALL.index_by(&:name)

    expect(by_name.fetch("announce").to_h).to eq(
      name: "announce", form: "announce", cost: 0, c_modifier: true, permit_bits: []
    )
    expect(by_name.fetch("anti").to_h).to eq(
      name: "anti", form: "anti <SECTS>", cost: 3, c_modifier: true, permit_bits: [ :NORM, :MONEY, :CAP ]
    )
    expect(by_name.fetch("add").permit_bits).to eq([ :GOD ])
    expect(by_name.fetch("add").permit_mask).to eq(described_class::PERMIT_BITS.fetch(:GOD))
  end
end
