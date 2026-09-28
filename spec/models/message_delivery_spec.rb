require "rails_helper"

RSpec.describe MessageDelivery, type: :model do
  let(:game) { FactoryBot.create(:game) }
  let(:sender) { FactoryBot.create(:country, game: game) }
  let(:message) { Message.create!(game: game, sender: sender, kind: :direct, body: "hi") }

  describe "associations" do
    it "belongs to the message and the receiving country" do
      country = FactoryBot.create(:country, game: game)
      delivery = message.deliveries.create!(recipient: country)

      expect(delivery.message).to eq(message)
      expect(delivery.recipient).to eq(country)
      expect(country.received_deliveries).to include(delivery)
    end
  end

  it "allows only one delivery per message and recipient" do
    country = FactoryBot.create(:country, game: game)
    message.deliveries.create!(recipient: country)

    duplicate = message.deliveries.new(recipient: country)

    expect(duplicate).not_to be_valid
  end

  it "starts unread and reads with a timestamp" do
    country = FactoryBot.create(:country, game: game)
    delivery = message.deliveries.create!(recipient: country)

    expect(delivery).to be_unread
    expect(MessageDelivery.unread).to include(delivery)

    delivery.update!(read_at: Time.current)

    expect(MessageDelivery.unread).not_to include(delivery)
  end
end
