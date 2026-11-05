require "rails_helper"

RSpec.describe GameStatusRefresher, "announcements", type: :model do
  include ActionCable::TestHelper

  let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", set_up_at: Time.current, turn: 41, next_update_at: 1.minute.ago.change(usec: 0)) }
  let(:streams) do
    %w[Freedonia Sylvania].each_with_index.map do |name, index|
      FactoryBot.create(:country, game: game, number: index + 1, name: name)
      EmpireOutputBroadcast.stream_name(game: "alpha", country: name)
    end
  end

  def refresh(turn:, next_update_at:)
    refresher = described_class.new(game.reload)
    allow(DeitySession).to receive(:open).and_yield({ "id" => "session-1" })
    allow(refresher).to receive_messages(read_turn: turn, read_next_update: next_update_at)
    refresher.call
  end

  def broadcasts_on(stream) = broadcasts(stream).map { |message| JSON.parse(message) }.join("\n")

  # R-90
  it "replaces the clock on every country's stream when the turn changes" do
    streams

    refresh(turn: 42, next_update_at: 8.minutes.from_now.utc)

    streams.each do |stream|
      expect(broadcasts_on(stream)).to include('action="replace"').and include('target="game-clock"').and include("42")
    end
  end

  # R-90
  it "leaves the clock alone when neither the turn nor the next update time changed" do
    streams

    refresh(turn: 41, next_update_at: game.next_update_at)

    streams.each { |stream| expect(broadcasts(stream)).to be_empty }
  end

  # R-90
  it "does not announce the first turn it ever reads" do
    game.update!(turn: nil)
    streams

    refresh(turn: 1, next_update_at: 8.minutes.from_now.utc)

    streams.each { |stream| expect(broadcasts(stream)).to be_empty }
  end

  # R-121
  it "refreshes the budget pane of each playing country when the turn changes, so Reload can appear" do
    streams
    game.countries.find_by(name: "Freedonia").update!(user: FactoryBot.create(:user))
    game.countries.find_by(name: "Sylvania").update_columns(user_id: nil)

    refresh(turn: 42, next_update_at: 8.minutes.from_now.utc)

    expect(broadcasts_on(streams.first)).to include('target="budget-pane"')
    expect(broadcasts_on(streams.last)).not_to include('target="budget-pane"')
  end

  it "puts nothing about the turn in any country's transcript or scrollback" do
    streams

    refresh(turn: 42, next_update_at: 8.minutes.from_now.utc)

    streams.each { |stream| expect(broadcasts_on(stream)).not_to include("empire-transcript") }
    game.countries.each do |country|
      expect(Scrollback.find_by(country: country)&.full_text.to_s).not_to include("Turn 42")
    end
  end
end
