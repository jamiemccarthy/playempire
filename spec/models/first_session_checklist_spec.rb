require "rails_helper"

RSpec.describe FirstSessionChecklist do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, number: 1, name: "Freedonia") }
  let!(:rival) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let(:sequence) { [ 0 ] }
  # What Empire prints when a move goes through (move.c).
  let(:moved) { "Total movement cost = 4\n123 mob left in 0,0" }

  def journal(line, as: country, output: "ok")
    sequence[0] += 1
    runs = output.split("\n").map { |text| { kind: "output", runs: [ { text: text } ] } }
    CommandJournal.record(game: game, country: as, sequence: sequence[0], issued_at: Time.current.iso8601,
                          command: line, output: runs)
  end

  def done_names(checklist = described_class.new(country))
    checklist.steps.select { |_step, done| done }.map { |step, _done| step.name }
  end

  # R-104
  it "starts with every step unticked" do
    expect(done_names).to be_empty
    expect(described_class.new(country)).to be_visible
  end

  # R-104
  it "lists the steps in order: break, the sector table, explore, designate, move, budget" do
    expect(described_class::STEPS.map(&:name)).to eq([ "break", "sector table", "explore", "designate", "move", "budget" ])
  end

  # R-104
  it "ticks a step when the country has typed its command" do
    journal("explore c 0,0 1 jh")

    expect(done_names).to eq(%w[explore])
  end

  # R-104
  it "ticks a step typed as an abbreviation Empire accepts, with arguments after it" do
    journal("des 2,0 m")

    expect(done_names).to eq(%w[designate])
  end

  # R-104
  it "does not tick a step for a word too short for Empire to resolve to it" do
    journal("b")

    expect(done_names).to be_empty
  end

  # R-104
  it "does not tick a step for a different command that merely starts alike" do
    journal("budgetx")

    expect(done_names).to be_empty
  end

  # R-104
  it "ignores another country's commands" do
    journal("budget", as: rival)

    expect(done_names).to be_empty
  end

  # R-104
  it "ticks the sector table step once the player has scrolled to it, and not from a typed command" do
    journal("sector table")
    expect(done_names).to be_empty

    country.update_columns(sector_table_viewed_at: Time.current)

    expect(done_names).to eq([ "sector table" ])
  end

  # R-104
  describe "the move step" do
    # R-104
    it "ticks for civilians moved to a coordinate an earlier designate named" do
      journal("designate 2,0 m")
      journal("move c 0,0 20 2,0", output: moved)

      expect(done_names).to include("move")
    end

    # R-104
    it "follows a typed path to its end and reads a designated rectangle" do
      journal("des 2:4,0 m")
      journal("mov civ 0,0 20 jjh", output: moved)

      expect(done_names).to include("move")
    end

    # R-104
    it "does not tick for a move into a sector no earlier designate named" do
      journal("designate 2,0 m")
      journal("move c 0,0 20 4,0", output: moved)
      journal("move c 0,0 20 jj", output: moved)

      expect(done_names).not_to include("move")
    end

    # R-104
    it "does not tick when the designate came after the move" do
      journal("move c 0,0 20 2,0", output: moved)
      journal("designate 2,0 m")

      expect(done_names).not_to include("move")
    end

    # R-104
    it "does not tick for moving something other than civilians" do
      journal("designate 2,0 m")
      journal("move m 0,0 20 2,0", output: moved)

      expect(done_names).not_to include("move")
    end

    # R-104
    it "does not tick for a move Empire refused" do
      journal("designate 2,0 m")
      journal("move c 0,0 20 2,0", output: "No mobility in 0,0")

      expect(done_names).not_to include("move")
    end
  end

  # R-104
  it "is no longer visible once every step is done" do
    journal("break")
    country.update_columns(sector_table_viewed_at: Time.current)
    journal("explore c 0,0 1 jh")
    journal("designate 2,0 m")
    journal("move c 0,0 20 2,0", output: moved)
    journal("budget")

    expect(described_class.new(country)).to be_complete
    expect(described_class.new(country)).not_to be_visible
  end

  # R-104
  it "is not visible once the country has dismissed it" do
    country.update_columns(checklist_dismissed_at: Time.current)

    expect(described_class.new(country)).not_to be_visible
  end

  # R-104
  it "watches for the sector table only while that step is open and the checklist shows" do
    expect(described_class.new(country)).to be_watching_sector_table

    country.update_columns(sector_table_viewed_at: Time.current)
    expect(described_class.new(country)).not_to be_watching_sector_table

    country.update_columns(sector_table_viewed_at: nil, checklist_dismissed_at: Time.current)
    expect(described_class.new(country)).not_to be_watching_sector_table
  end

  # R-104
  it "refreshes the pane over the country's stream when a command is journaled" do
    stream = EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia")

    expect { journal("explore") }.to have_broadcasted_to(stream).with { |data|
      expect(data).to include("checklist-pane")
    }
  end
end
