require "rails_helper"

RSpec.describe "Admin moderation queue", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:non_admin) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:reporter) { FactoryBot.create(:country, game: game).user }

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def open_report
    sender = FactoryBot.create(:country, game: game)
    message = Message.create!(game: game, sender: sender, kind: :direct, body: "offensive text")
    Report.capture(recordable: message, reporter: reporter)
  end

  def open_serious_match
    Word.create!(kind: :serious, word: "bastard")
    sender = FactoryBot.create(:country, game: game)
    Message.create!(game: game, sender: sender, kind: :direct, body: "a bastard you say").serious_matches.first
  end

  def open_forum_serious_match
    Word.create!(kind: :serious, word: "bastard")
    author = FactoryBot.create(:user)
    category = ForumCategory.create!(name: "AARs")
    ForumPost.create!(
      thread: ForumThread.create!(category: category, author: author, title: "Season one"),
      author: author,
      body: "that bastard won"
    ).serious_matches.first
  end

  describe "GET the queue" do
    # R-113
    it "shows each report's and match's time as one the browser puts in the viewer's zone" do
      report = open_report
      match = open_serious_match
      sign_in_as(admin)

      get admin_moderation_path

      [ report.created_at, match.created_at ].each do |time|
        expect(response.body).to include(%(<time datetime="#{time.utc.iso8601}" data-controller="local-time">))
      end
    end

    it "lists reports and serious word hits for an admin" do
      open_report
      open_serious_match
      sign_in_as(admin)

      get admin_moderation_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("offensive text", "bastard", "Open")
    end

    it "lists a serious word hit from a forum post alongside the in-game ones" do
      open_forum_serious_match
      sign_in_as(admin)

      get admin_moderation_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("bastard", "that bastard won", "Forum post")
    end

    it "returns 404 for a signed-in non-admin" do
      sign_in_as(non_admin)

      get admin_moderation_path

      expect(response).to have_http_status(:not_found)
    end

    it "redirects to sign in when unauthenticated" do
      get admin_moderation_path

      expect(response).to redirect_to(new_session_path)
    end
  end

  describe "resolving an item" do
    it "marks a report resolved" do
      report = open_report
      sign_in_as(admin)

      post admin_moderation_resolve_path, params: { kind: "report", id: report.id }

      expect(response).to redirect_to(admin_moderation_path)
      expect(report.reload.resolved_at).to be_present
    end

    it "marks a serious match resolved" do
      match = open_serious_match
      sign_in_as(admin)

      post admin_moderation_resolve_path, params: { kind: "serious_match", id: match.id }

      expect(response).to redirect_to(admin_moderation_path)
      expect(match.reload.resolved_at).to be_present
    end

    it "does nothing to an unknown kind" do
      match = open_serious_match
      sign_in_as(admin)

      post admin_moderation_resolve_path, params: { kind: "nonsense", id: match.id }

      expect(response).to redirect_to(admin_moderation_path)
      expect(match.reload.resolved_at).to be_nil
    end
  end
end
