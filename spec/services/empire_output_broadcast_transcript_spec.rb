require "rails_helper"

RSpec.describe EmpireOutputBroadcast, "transcript contents" do
  include ActionCable::TestHelper

  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, name: "Freedonia") }
  let(:stream) { described_class.stream_name(game: "alpha", country: "Freedonia") }

  def sent = broadcasts(stream).map { |message| ActiveSupport::JSON.decode(message) }

  # R-112
  it "accepts only the kinds Empire sends and the player's own side of the conversation" do
    expect(described_class::KINDS).to match_array(%w[batch flash inform exit refused echo answer])
    %w[turn hint nonsense].each do |kind|
      expect(described_class.deliver(game: "alpha", country: "Freedonia", payload: { kind: kind, text: "app text" })).to be(false)
    end
    expect(sent).to be_empty
  end

  # R-112
  it "puts a refusal on the status line, never in the transcript or scrollback" do
    described_class.refusal(game: "alpha", country: "Freedonia", text: "You are sending announce too often.")

    expect(sent.size).to eq(1)
    expect(sent.first).to include(%(target="command-status")).and include("too often")
    expect(sent.first).not_to include("empire-transcript")
    expect(Scrollback.find_by(country: country)&.full_text.to_s).not_to include("too often")
  end

  # R-94
  it "raises a new-message alert on the alert feed, not in the transcript" do
    described_class.alert(game: "alpha", country: "Freedonia", kind: "message")

    expect(sent.first).to include(%(target="tab-alert-feed")).and include(%(data-alert="message"))
    expect(sent.first).not_to include("empire-transcript")
  end
end
