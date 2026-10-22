require "rails_helper"

# R-44
RSpec.describe MessageBroadcast, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:sender) { FactoryBot.create(:country, game: game, number: 1, name: "Freedonia") }

  # Built directly rather than through MessageDealer, so a `wall` need not go
  # out to Empire — this service only cares about what a stored message has.
  def message(kind, recipients)
    record = Message.create!(game: game, sender: sender, kind: kind, body: "psst")
    recipients.each { |r| record.deliveries.create!(recipient: r) }
    record
  end

  describe ".deliver" do
    it "raises a tab alert and updates the unread count, writing nothing to the transcript" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      recorded = message(:direct, [ ally ])
      stream = EmpireOutputBroadcast.stream_name(game: "alpha", country: "Sylvania")

      expect(EmpireOutputBroadcast).not_to receive(:deliver)
      expect(EmpireOutputBroadcast).to receive(:alert).with(game: "alpha", country: "Sylvania", kind: "message")
      expect(Turbo::StreamsChannel).to receive(:broadcast_replace_to).with(
        stream, target: "messages-unread-count", partial: "messages/unread_count", locals: { count: 1 }
      )

      described_class.deliver(recorded)
    end

    it "does not tell the author about their own broadcast" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      recorded = message(:announce, [ sender, ally ])

      expect(EmpireOutputBroadcast).to receive(:alert).once.with(game: "alpha", country: "Sylvania", kind: "message")

      described_class.deliver(recorded)
    end

    it "raises no alert for a recipient who has paused alerts, but updates their unread count and delivers" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      ally.user.update!(pause_alerts: true)
      recorded = message(:direct, [ ally ])

      expect(EmpireOutputBroadcast).not_to receive(:alert)
      expect(Turbo::StreamsChannel).to receive(:broadcast_replace_to)
        .with(anything, hash_including(target: "messages-unread-count"))

      described_class.deliver(recorded)

      expect(ally.received_deliveries).to include(recorded.deliveries.first)
    end
  end
end
