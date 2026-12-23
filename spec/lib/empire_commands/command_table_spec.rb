# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("game_containers/lib/game_containers").to_s

require_relative "../../../lib/empire_commands/command_table"

# R-57
RSpec.describe EmpireCommands::CommandTable do
  it "was generated from the same commit as the server image the app deploys" do
    expect(GameContainers::Docker::PRODUCTION_IMAGE).to end_with(":sha-#{described_class::SOURCE_COMMIT}"),
      "run `bin/rails command_table:generate`"
  end

  it "holds every command in Empire's list, once each" do
    expect(described_class::ALL.size).to eq(183)
    expect(described_class::ALL.map(&:name).uniq.size).to eq(183)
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
  end

  it "is read from a file git ignores, so Empire's list isn't in this repository" do
    path = Pathname(described_class::PATH).relative_path_from(Rails.root).to_s

    expect(Rails.root.join(".gitignore").read.lines(chomp: true)).to include("/#{path}")
  end
end
