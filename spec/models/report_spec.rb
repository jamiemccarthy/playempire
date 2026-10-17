require "rails_helper"

# R-46
RSpec.describe Report, type: :model do
  let(:game) { FactoryBot.create(:game) }
  let(:sender) { FactoryBot.create(:country, game: game) }
  let(:reporter) { FactoryBot.create(:user) }
  let(:message) { Message.create!(game: game, sender: sender, kind: :direct, body: "offensive text") }

  describe ".capture" do
    it "snapshots the recordable's body and sender so it outlives it" do
      report = Report.capture(recordable: message, reporter: reporter)
      message.destroy!

      expect(report.reload.body).to eq("offensive text")
      expect(report.sender_name).to eq(sender.name)
      expect(report.game).to eq(game)
      expect(report.reporter).to eq(reporter)
    end

    it "keeps a reference to the recordable while it still exists" do
      expect(Report.capture(recordable: message, reporter: reporter).reportable).to eq(message)
    end

    # A forum post is the second caller of the same report: it lands in
    # the same admin queue, with no game because a board post is not in one.
    it "captures a forum post the same way, with no game" do
      post_author = FactoryBot.create(:user)
      post = ForumPost.create!(thread: ForumThread.create!(
        category: ForumCategory.create!(name: "Strategy"),
        author: post_author,
        title: "Openers"
      ), author: post_author, body: "a serious allegation")

      report = Report.capture(recordable: post, reporter: reporter)

      expect(report.reportable).to eq(post)
      expect(report.body).to eq("a serious allegation")
      expect(report.sender_name).to eq(post_author.email_address)
      expect(report.game).to be_nil
    end
  end
end
