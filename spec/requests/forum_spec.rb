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

  describe "game-reference embeds (AE3/AE4)" do
    let(:finished_game) do
      FactoryBot.create(:game, name: "epic", status: "finished", finished_at: Time.current)
    end
    let(:player) { FactoryBot.create(:user) }

    before do
      # A single-turn finished world: one owned sector at (2,2) and a second
      # country, so the embed's ownership chart and owner-name map both render.
      WorldSnapshot.capture!(
        game: finished_game, turn: 5,
        tables: {
          "sect"  => [ { "xloc" => 2, "yloc" => 2, "owner" => 1, "effic" => 100 } ],
          "nat"   => [ { "cnum" => 1, "cname" => "Freedonia" } ],
          "ship"  => [],
          "plane" => [],
          "land"  => [],
          "nuke"  => []
        }
      )
    end

    it "renders a sector-window embed for a finished game, signed out" do
      post_body = "the pivot was [[game:epic|sector:2,2@5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("turn 5", "around (2, 2)")
      # The ownership-coloured cell for the owned sector.
      expect(response.body).to include("pe-map__cell--own")
    end

    it "leaves a reference to an unknown game as literal text, not an error" do
      post_body = "see [[game:nope|sector:1,1]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("[[game:nope|sector:1,1]]")
      expect(response.body).to_not include("pe-embed", "around")
    end

    it "keeps a running game's embed hidden from a signed-in player" do
      running = FactoryBot.create(:game, name: "live", status: "running")
      WorldSnapshot.capture!(
        game: running, turn: 1,
        tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
                  "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
      )
      FactoryBot.create(:forum_post, thread: thread, author: author,
                                       body: "[[game:live|sector:0,0]]")
      sign_in_as(player)

      get forum_category_thread_path(category, thread)

      # The reference stays textual; no embed leaks a running game.
      expect(response.body).to include("[[game:live|sector:0,0]]")
      expect(response.body).to_not include("pe-embed")
    end

    it "masks a replaceable word in the prose around an embed" do
      Word.create!(kind: :replaceable, word: "damn")
      post_body = "really [[game:epic|sector:2,2@5]] damn now"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      sign_in_as(author)
      get forum_category_thread_path(category, thread)

      expect(response.body).to include("really")
      expect(response.body).to include("XXXX now")
      # The game name and coordinates survive masking because the embed was
      # extracted before the word list ran.
      expect(response.body).to include("turn 5")
    end

    it "renders a slice embed as an <img> to the gated endpoint once the GIF is cached" do
      slice = Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
      slice.file.attach(io: StringIO.new("gif-bytes"), filename: "slice.gif", content_type: "image/gif")
      post_body = "watch [[game:epic|slice:2,2@5..5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("/games/epic/slices/#{slice.id}")
      expect(response.body).to include('class="pe-embed__slice"')
    end

    it "shows a preparing line for a slice whose GIF is not rendered yet" do
      Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
      post_body = "watch [[game:epic|slice:2,2@5..5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("Preparing animated slice")
    end
  end
end
