require "rails_helper"

# AD7's masking belongs to the reader: the replaceable word list masks what a
# reader's own inbox renders, never the stored message. Only a real browser
# shows that the toggle changes the page while the database keeps the original
# word (AD12).
RSpec.describe "Words are masked for each reader", type: :system do
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let(:sender_user) { FactoryBot.create(:user) }
  let(:recipient_user) { FactoryBot.create(:user) }
  let!(:freedonia) { FactoryBot.create(:country, game: game, user: sender_user, number: 1, name: "Freedonia") }
  let!(:sylvania) { FactoryBot.create(:country, game: game, user: recipient_user, number: 2, name: "Sylvania") }

  before do
    # The word lists live in the database (AD7). Seed one replaceable word so
    # this message has something to mask. The serious list, which masks
    # regardless of the reader's switch, is asserted in the masking service
    # spec rather than repeated here.
    Word.create!(kind: :replaceable, word: "damn")
  end

  it "masks the word on the page, keeps the store raw, and unmasks when the reader turns it off" do
    MessageDealer.deliver(game: game, sender: freedonia, kind: :direct, body: "really damn now", to: [ sylvania ])

    sign_in_as(recipient_user)
    visit game_messages_path(game)

    # The reader's switch masks on by default: Xs of the same length, and the
    # word as written gone from the page...
    expect(page).to have_css(".pe-messages__body", text: "really XXXX now")
    expect(page).to have_no_text("really damn now")
    # ...but the word as written is what was stored. Only the render masks.
    expect(Message.last.body).to eq("really damn now")

    # The reader's own switch turns the mask off, and the word shows raw.
    js_click_button "Mask words on"
    expect(page).to have_css(".pe-messages__body", text: "really damn now")

    # And back on again — the stored message is still the original either way.
    js_click_button "Mask words off"
    expect(page).to have_css(".pe-messages__body", text: "really XXXX now")
    expect(Message.last.body).to eq("really damn now")
  end
end
