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

  # R-91
  it "appends a turn divider to every country's stream and scrollback when the turn changes" do
    streams

    refresh(turn: 42, next_update_at: 8.minutes.from_now.utc)

    streams.each do |stream|
      expect(broadcasts_on(stream)).to include("pe-transcript__line--turn").and include("── Turn 42 ──")
    end
    game.countries.each do |country|
      expect(Scrollback.find_by!(country: country).full_text).to include("── Turn 42 ──")
    end
  end

  # R-91
  it "adds no divider when only the next update time changes" do
    streams

    refresh(turn: 41, next_update_at: 8.minutes.from_now.utc)

    streams.each { |stream| expect(broadcasts_on(stream)).not_to include("Turn 4") }
  end
end
