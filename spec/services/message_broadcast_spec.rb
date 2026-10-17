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
    it "announces the kind and sender in the recipient's transcript and updates their unread count" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      recorded = message(:direct, [ ally ])
      stream = EmpireOutputBroadcast.stream_name(game: "alpha", country: "Sylvania")

      expect(EmpireOutputBroadcast).to receive(:deliver).with(
        game: "alpha", country: "Sylvania",
        payload: { kind: "inform", text: "New message from Freedonia" }
      )
      expect(Turbo::StreamsChannel).to receive(:broadcast_replace_to).with(
        stream, target: "messages-unread-count", partial: "messages/unread_count", locals: { count: 1 }
      )

      described_class.deliver(recorded)
    end

    it "names an allied message when the kind is wall" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      recorded = message(:wall, [ ally ])

      expect(EmpireOutputBroadcast).to receive(:deliver).with(
        game: "alpha", country: "Sylvania",
        payload: { kind: "inform", text: "New allied message from Freedonia" }
      )

      described_class.deliver(recorded)
    end

    it "does not tell the author about their own broadcast" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      recorded = message(:announce, [ sender, ally ])

      expect(EmpireOutputBroadcast).to receive(:deliver).with(
        game: "alpha", country: "Sylvania",
        payload: { kind: "inform", text: "New announcement from Freedonia" }
      )

      described_class.deliver(recorded)
    end

    it "stays quiet toward a recipient who has muted notifications, but still delivers" do
      ally = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
      ally.user.update!(mute_notifications: true)
      recorded = message(:direct, [ ally ])

      expect(EmpireOutputBroadcast).not_to receive(:deliver)
      expect(Turbo::StreamsChannel).not_to receive(:broadcast_replace_to)

      described_class.deliver(recorded)

      expect(ally.received_deliveries).to include(recorded.deliveries.first)
    end
  end
end
