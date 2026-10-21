require "rails_helper"

RSpec.describe FirstSessionChecklist do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, number: 1, name: "Freedonia") }
  let!(:rival) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let(:sequence) { [ 0 ] }

  def journal(line, as: country)
    sequence[0] += 1
    CommandJournal.record(game: game, country: as, sequence: sequence[0], issued_at: Time.current.iso8601,
                          command: line, output: [ { kind: "output", runs: [ { text: "ok" } ] } ])
  end

  def done_names(checklist = described_class.new(country))
    checklist.steps.select { |_step, done| done }.map { |step, _done| step.command }
  end

  # R-104
  it "starts with every step unticked" do
    expect(done_names).to be_empty
    expect(described_class.new(country)).to be_visible
  end

  # R-104
  it "ticks a step when the country has typed its command" do
    journal("census")

    expect(done_names).to eq(%w[census])
  end

  # R-104
  it "ticks a step typed as an abbreviation Empire accepts, with arguments after it" do
    journal("des 2,0 m")

    expect(done_names).to eq(%w[designate])
  end

  # R-104
  it "does not tick a step for a word too short for Empire to resolve to it" do
    journal("s")

    expect(done_names).to be_empty
  end

  # R-104
  it "does not tick a step for a different command that merely starts alike" do
    journal("cens")
    journal("censusx")

    expect(done_names).to eq(%w[census])
  end

  # R-104
  it "ignores another country's commands" do
    journal("census", as: rival)

    expect(done_names).to be_empty
  end

  # R-104
  it "is no longer visible once every step is done" do
    described_class::STEPS.each { |step| journal(step.command) }

    expect(described_class.new(country)).to be_complete
    expect(described_class.new(country)).not_to be_visible
  end

  # R-104
  it "is not visible once the country has dismissed it" do
    country.update_columns(checklist_dismissed_at: Time.current)

    expect(described_class.new(country)).not_to be_visible
  end

  # R-104
  it "refreshes the pane over the country's stream when a command is journaled" do
    stream = EmpireOutputBroadcast.stream_name(game: "alpha", country: "Freedonia")

    expect { journal("census") }.to have_broadcasted_to(stream).with { |data|
      expect(data).to include("checklist-pane")
    }
  end
end
