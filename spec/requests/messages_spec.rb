require "rails_helper"

RSpec.describe "Messages", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let!(:other) { FactoryBot.create(:country, game: game, user: FactoryBot.create(:user), number: 2, name: "Sylvania") }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  describe "GET the inbox" do
    it "sends someone who is not signed in to sign in" do
      get game_messages_path(game)

      expect(response).to redirect_to(new_session_path)
    end

    it "sends a signed-in player without a country to the game's page" do
      other_user = FactoryBot.create(:user)
      post session_path, params: { email_address: other_user.email_address, password: "passwordnjR5ywKTD9IX" }

      get game_messages_path(game)

      expect(response).to redirect_to(game_path(game))
    end

    it "lists the player's received messages with their read state" do
      sender = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "fall back", to: [ country ])

      sign_in
      get game_messages_path(game)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Erewhon", "fall back", "Unread")
    end
  end

  # R-131
  describe "the Sent list" do
    it "lists what the player sent, newest first, with who each was addressed to" do
      third = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      MessageDealer.deliver(game: game, sender: country, kind: :direct, body: "first word", to: [ other, third ])
      travel 1.minute do
        MessageDealer.deliver(game: game, sender: country, kind: :announce, body: "second word")
      end
      MessageDealer.deliver(game: game, sender: other, kind: :direct, body: "not mine", to: [ country ])

      sign_in
      get game_messages_path(game)

      sent = Nokogiri::HTML(response.body).at_css("#messages-sent")
      expect(sent.text).to include("To Sylvania and Erewhon", "first word", "To every country", "second word")
      expect(sent.text).not_to include("not mine")
      expect(sent.text.index("second word")).to be < sent.text.index("first word")
    end

    it "names a country the message was addressed to even when a block kept it from arriving" do
      third = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      Block.place(third.user, user)
      MessageDealer.deliver(game: game, sender: country, kind: :direct, body: "psst", to: [ other, third ])

      sign_in
      get game_messages_path(game)

      expect(Nokogiri::HTML(response.body).at_css("#messages-sent").text).to include("To Sylvania and Erewhon")
    end

    it "says so when nothing has been sent" do
      sign_in
      get game_messages_path(game)

      expect(Nokogiri::HTML(response.body).at_css("#messages-sent").text).to include("Nothing sent yet.")
    end
  end

  describe "POST to send" do
    before { sign_in }

    it "sends a direct message to the named countries and broadcasts it" do
      expect(MessageBroadcast).to receive(:deliver)

      post game_messages_path(game), params: {
        message: { kind: "direct", body: "psst", recipient_names: "Sylvania" }
      }

      expect(response).to redirect_to(game_messages_path(game))
      message = Message.last
      expect(message.kind).to eq("direct")
      expect(message.sender).to eq(country)
      expect(message.deliveries.map(&:recipient)).to contain_exactly(other)
    end

    it "sends an announce to every country" do
      expect {
        post game_messages_path(game), params: {
          message: { kind: "announce", body: "meeting at dawn", recipient_names: "" }
        }
      }.to change(country.received_deliveries, :count).by(1)
       .and change(other.received_deliveries, :count).by(1)
    end

    it "sends a wall through the allies search" do
      message = instance_double(Message, deliveries: MessageDelivery.none)
      allow(MessageDealer).to receive(:deliver).and_return(message)

      post game_messages_path(game), params: {
        message: { kind: "wall", body: "hold the line", recipient_names: "" }
      }

      expect(MessageDealer).to have_received(:deliver)
        .with(game: game, sender: country, kind: "wall", body: "hold the line", to: nil)
    end

    it "refuses to send a blank message" do
      post game_messages_path(game), params: {
        message: { kind: "announce", body: "   ", recipient_names: "" }
      }

      expect(response).to redirect_to(game_messages_path(game))
      follow_redirect!
      expect(response.body).to include("Say something")
    end

    it "refuses a direct message naming a country that does not exist" do
      post game_messages_path(game), params: {
        message: { kind: "direct", body: "yo", recipient_names: "Narnia" }
      }

      expect(response).to redirect_to(game_messages_path(game))
      follow_redirect!
      expect(response.body).to include("No country named")
    end
  end

  describe "marking all read" do
    it "clears the read state on every unread delivery for this player" do
      sender = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      first = MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "fall back", to: [ country ])
      second = MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "again", to: [ country ])

      sign_in
      post game_messages_mark_read_path(game)

      expect(response).to redirect_to(game_messages_path(game))
      expect(country.received_deliveries.unread).to be_empty
      expect(second.deliveries.first.reload.read_at).to be_present
    end
  end

  describe "muting notifications" do
    it "toggles whether a live arrival is pushed at all" do
      sign_in

      expect { post game_message_pause_alerts_path(game) }.to change { user.reload.pause_alerts }
        .from(false).to(true)
    end
  end

  describe "blocking a sender" do
    it "blocks and unblocks a sender from one of their messages" do
      sender = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      message = MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "yo", to: [ country ])

      sign_in
      post game_message_block_path(game, message)

      expect(Block.between?(user, sender.user)).to be(true)

      post game_message_unblock_path(game, message)

      expect(Block.between?(user, sender.user)).to be(false)
    end

    it "does not deliver a message to a country that has blocked the sender" do
      third = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      Block.place(third.user, user)
      sign_in

      post game_messages_path(game), params: {
        message: { kind: "direct", body: "psst", recipient_names: "Erewhon, Sylvania" }
      }

      message = Message.last
      expect(message.deliveries.map(&:recipient)).to contain_exactly(other)
    end
  end

  # R-47
  describe "the reader's word-list mask" do
    it "toggles the replaceable list on and off" do
      sign_in

      expect { post game_message_mask_path(game) }
        .to change { user.reload.mask_language }.from(true).to(false)
    end

    it "masks a replaceable word in the inbox when the switch is on and shows it raw when off" do
      Word.create!(kind: :replaceable, word: "damn")
      sender = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "oh damn", to: [ country ])
      sign_in

      get game_messages_path(game)
      expect(response.body).to include("oh XXXX")
      expect(response.body).not_to include("oh damn")

      user.update!(mask_language: false)
      get game_messages_path(game)
      expect(response.body).to include("oh damn")
    end
  end

  describe "reporting a message" do
    it "captures a report of that message for the game" do
      sender = FactoryBot.create(:country, game: game, number: 3, name: "Erewhon")
      message = MessageDealer.deliver(game: game, sender: sender, kind: :direct, body: "offensive", to: [ country ])

      sign_in
      expect { post game_message_report_path(game, message) }.to change(Report, :count).by(1)

      report = Report.last
      expect(report.game).to eq(game)
      expect(report.reportable).to eq(message)
      expect(report.reporter).to eq(user)
      expect(report.body).to eq("offensive")
    end
  end
end
