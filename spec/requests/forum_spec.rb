require "rails_helper"

# The message board (AE1/AE2): a global forum read signed out, posted to signed
# in, whose words run through the same moderation as an in-game message.
RSpec.describe "Forum", type: :request do
  let(:category) { FactoryBot.create(:forum_category, name: "Strategy") }
  let(:author) { FactoryBot.create(:user) }
  let!(:thread) do
    FactoryBot.create(:forum_thread, category: category, author: author, title: "Openers")
  end
  let!(:opening_post) do
    FactoryBot.create(:forum_post, thread: thread, author: author, body: "fall back to the capital")
  end

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "password123" }
  end

  describe "reading, signed out" do
    it "lists the categories" do
      get forum_categories_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Strategy")
    end

    it "lists a category's threads and shows a thread" do
      get forum_category_path(category)
      expect(response.body).to include("Openers", author.email_address)

      get forum_category_thread_path(category, thread)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("fall back to the capital", author.email_address, "to reply")
    end
  end

  describe "starting a thread" do
    it "sends a signed-out visitor to sign in" do
      get new_forum_category_thread_path(category)
      expect(response).to redirect_to(new_session_path)
    end

    it "creates a thread with its first post for a signed-in player" do
      sign_in_as(author)

      expect {
        post forum_category_threads_path(category),
             params: { forum_thread: { title: "Risky moves", body: "go wide early" } }
      }.to change(ForumThread, :count).by(1).and change(ForumPost, :count).by(1)

      expect(response).to redirect_to(forum_category_thread_path(category, ForumThread.order(:created_at).last))
      expect(ForumThread.last.author).to eq(author)
    end

    it "refuses a thread with no title or body" do
      sign_in_as(author)
      get new_forum_category_thread_path(category)
      post forum_category_threads_path(category),
           params: { forum_thread: { title: "", body: "" } }

      expect(ForumThread.count).to eq(1) # only the one created in `let!`
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  describe "replying" do
    it "posts an answer for a signed-in player" do
      sign_in_as(author)

      expect {
        post forum_category_thread_posts_path(category, thread),
             params: { forum_post: { body: "second the plan" } }
      }.to change(ForumPost, :count).by(1)

      expect(response).to redirect_to(forum_category_thread_path(category, thread))
    end

    it "refuses an empty reply" do
      sign_in_as(author)
      post forum_category_thread_posts_path(category, thread),
           params: { forum_post: { body: "   " } }

      expect(ForumPost.count).to eq(1)
      expect(response).to redirect_to(forum_category_thread_path(category, thread))
    end
  end

  describe "the shared moderation (AE2)" do
    it "records a serious word in a forum post for the admin queue" do
      Word.create!(kind: :serious, word: "bastard")
      sign_in_as(author)

      expect {
        post forum_category_threads_path(category),
             params: { forum_thread: { title: "Report", body: "that bastard won" } }
      }.to change(SeriousMatch, :count).by(1)

      match = SeriousMatch.last
      expect(match.recordable).to eq(ForumPost.last)
      expect(match.game).to be_nil
    end

    it "masks a replaceable word for a reader with the mask on" do
      Word.create!(kind: :replaceable, word: "damn")
      FactoryBot.create(:forum_post, thread: thread, author: author, body: "really damn now")

      sign_in_as(author)
      get forum_category_thread_path(category, thread)

      expect(response.body).to include("really XXXX now")
      expect(response.body).to_not include("really damn now")
      # Storage is untouched; the mask is only the render.
      expect(ForumPost.last.body).to eq("really damn now")
    end

    it "hides a blocked author's posts from the reader" do
      blocker = FactoryBot.create(:user)
      Block.place(blocker, author)
      sign_in_as(blocker)

      get forum_category_thread_path(category, thread)

      expect(response.body).to_not include("fall back to the capital")
    end
  end
end
