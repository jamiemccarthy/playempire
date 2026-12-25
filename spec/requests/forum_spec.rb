require "rails_helper"

# The message board: a global forum read signed out, posted to signed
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
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-49
  describe "reading, signed out" do
    it "lists the categories" do
      get forum_categories_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Strategy")
    end

    it "lists a category's threads and shows a thread" do
      get forum_category_path(category)
      expect(response.body).to include("Openers", author.display_name)

      get forum_category_thread_path(category, thread)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("fall back to the capital", author.display_name, "to reply")
    end
  end

  # R-117
  describe "authors" do
    it "are named by display name, never by email address" do
      get forum_category_path(category)
      expect(response.body).not_to include(author.email_address)

      get forum_category_thread_path(category, thread)
      expect(response.body).not_to include(author.email_address)
    end

    it "set a display name before starting a thread or replying" do
      nameless = FactoryBot.create(:user, display_name: nil)
      sign_in_as(nameless)

      get new_forum_category_thread_path(category)
      expect(response).to redirect_to(account_path)

      expect do
        post forum_category_thread_posts_path(category, thread), params: { forum_post: { body: "me too" } }
      end.not_to change(ForumPost, :count)
      expect(response).to redirect_to(account_path)
    end
  end

  # R-49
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

  # R-80
  describe "posting limits" do
    before { ActionController::Base.cache_store.clear }

    it "refuses a player's replies past the limit, and still takes another player's" do
      sign_in_as(author)
      Forum::PostsController::POST_LIMIT.times do |n|
        post forum_category_thread_posts_path(category, thread), params: { forum_post: { body: "reply #{n}" } }
      end

      expect {
        post forum_category_thread_posts_path(category, thread), params: { forum_post: { body: "one more" } }
      }.not_to change(ForumPost, :count)
      expect(flash[:alert]).to include("too fast")

      delete session_path
      sign_in_as(FactoryBot.create(:user))
      expect {
        post forum_category_thread_posts_path(category, thread), params: { forum_post: { body: "my turn" } }
      }.to change(ForumPost, :count).by(1)
    end

    it "refuses a player's new threads past the limit" do
      sign_in_as(author)
      Forum::ThreadsController::THREAD_LIMIT.times do |n|
        post forum_category_threads_path(category),
             params: { forum_thread: { title: "Thread #{n}", body: "opening #{n}" } }
      end

      expect {
        post forum_category_threads_path(category),
             params: { forum_thread: { title: "One more", body: "opening" } }
      }.not_to change(ForumThread, :count)
      expect(response).to redirect_to(forum_category_path(category))
    end
  end

  # R-49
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

  # R-181
  describe "the size of a post" do
    before { sign_in_as(author) }

    def reply(body) = post(forum_category_thread_posts_path(category, thread), params: { forum_post: { body: body } })

    def start_thread(title: "Risky moves", body: "go wide early")
      post forum_category_threads_path(category), params: { forum_thread: { title: title, body: body } }
    end

    it "is limited in a reply, counting a line break as the browser does" do
      longest = "a\r\n" * (ForumPost::MAX_LENGTH / 2 - 1) + "ab"
      expect { reply(longest) }.to change(ForumPost, :count).by(1)
      expect { reply("a" * (ForumPost::MAX_LENGTH + 1)) }.not_to change(ForumPost, :count)
      expect(flash[:alert]).to eq("That's too long. A post can have at most 10,000 characters.")
    end

    it "is limited in a new thread, which keeps what was typed and says why" do
      typed = "a" * (ForumPost::MAX_LENGTH + 1)
      expect { start_thread(body: typed) }.not_to change(ForumThread, :count)

      expect(response).to have_http_status(:unprocessable_content)
      page = Capybara.string(response.body)
      expect(page).to have_css(".pe-flash", text: "That's too long.")
      expect(page).to have_field("Title", with: "Risky moves")
      expect(page.find_field("First post").value.strip).to eq(typed)
    end

    it "is limited in a title" do
      expect { start_thread(title: "a" * ForumThread::MAX_TITLE_LENGTH) }.to change(ForumThread, :count).by(1)
      expect { start_thread(title: "a" * (ForumThread::MAX_TITLE_LENGTH + 1)) }.not_to change(ForumThread, :count)
      expect(Capybara.string(response.body)).to have_css(".pe-flash", text: "That title is too long.")
    end
  end

  # R-49
  describe "the shared moderation" do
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

    it "masks only the serious words for a reader with the mask off" do
      Word.create!(kind: :replaceable, word: "damn")
      Word.create!(kind: :serious, word: "bastard")
      FactoryBot.create(:forum_post, thread: thread, author: author, body: "that damn bastard won")
      author.update!(mask_language: false)

      sign_in_as(author)
      get forum_category_thread_path(category, thread)

      expect(response.body).to include("that damn XXXXXXX won")
      expect(response.body).to_not include("bastard")
    end

    it "masks a thread's title in its page, the browser tab and the category's list" do
      Word.create!(kind: :replaceable, word: "damn")
      Word.create!(kind: :serious, word: "bastard")
      titled = FactoryBot.create(:forum_thread, category: category, author: author, title: "That damn bastard")
      author.update!(mask_language: false)

      [ [ "That XXXX XXXXXXX", nil ], [ "That damn XXXXXXX", author ] ].each do |shown, reader|
        sign_in_as(reader) if reader
        get forum_category_thread_path(category, titled)
        expect(Capybara.string(response.body)).to have_css("h1", exact_text: shown)
        expect(response.body).to include("<title>#{shown} — Forum")
        get forum_category_path(category)
        expect(Capybara.string(response.body)).to have_link(shown, exact: true)
      end
    end

    it "records a serious word in a thread's title for the admin queue" do
      Word.create!(kind: :serious, word: "bastard")
      sign_in_as(author)

      expect {
        post forum_category_threads_path(category),
             params: { forum_thread: { title: "That bastard", body: "won" } }
      }.to change(SeriousMatch, :count).by(1)

      expect(SeriousMatch.last).to have_attributes(recordable: ForumThread.last, word: "bastard", game: nil)
    end

    it "hides a blocked author's posts from the reader" do
      blocker = FactoryBot.create(:user)
      Block.place(blocker, author)
      sign_in_as(blocker)

      get forum_category_thread_path(category, thread)

      expect(response.body).to_not include("fall back to the capital")
    end
  end

  describe "game-reference embeds" do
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

    # R-42
    it "renders a sector-window embed for a finished game, signed out" do
      post_body = "the pivot was [[game:epic|sector:2,2|turn:5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("turn 5", "around (2, 2)")
      owned = Capybara.string(response.body).find(".pe-embed .pe-world__sector")
      expect(owned["data-owner"]).to eq("1")
    end

    # R-50
    it "leaves a reference to an unknown game as literal text, not an error" do
      post_body = "see [[game:nope|sector:1,1]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("[[game:nope|sector:1,1]]")
      expect(response.body).to_not include("pe-embed", "around")
    end

    # R-50
    it "keeps a reference inside a code span as literal text, not an embed" do
      post_body = "write it like `[[game:epic|sector:2,2|turn:5]]` to embed"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      # The backticked tag is the poster showing the syntax, not asking for an
      # embed, so it renders as a code span and no figure appears.
      expect(response.body).to include("[[game:epic|sector:2,2|turn:5]]")
      expect(response.body).to_not include("pe-embed")
    end

    # R-50
    it "keeps a reference inside a fenced code block as literal text" do
      post_body = "```\n[[game:epic|sector:2,2|turn:5]]\n```"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("[[game:epic|sector:2,2|turn:5]]")
      expect(response.body).to_not include("pe-embed")
    end

    # R-42
    it "keeps a running game's reference as text for everyone, an admin included" do
      running = FactoryBot.create(:game, name: "live", status: "running")
      WorldSnapshot.capture!(
        game: running, turn: 1,
        tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
                  "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
      )
      [ "sector:0,0", "sector:0,0|turn:1..1" ].each do |reference|
        FactoryBot.create(:forum_post, thread: thread, author: author, body: "[[game:live|#{reference}]]")
      end

      [ nil, player, FactoryBot.create(:user, :admin) ].each do |reader|
        sign_in_as(reader) if reader
        get forum_category_thread_path(category, thread)

        expect(response.body).to include("[[game:live|sector:0,0]]", "[[game:live|sector:0,0|turn:1..1]]")
        expect(response.body).to_not include("pe-embed")
      end
      expect(Slice.count).to eq(0)
    end

    it "masks a replaceable word in the prose around an embed" do
      Word.create!(kind: :replaceable, word: "damn")
      post_body = "really [[game:epic|sector:2,2|turn:5]] damn now"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      sign_in_as(author)
      get forum_category_thread_path(category, thread)

      expect(response.body).to include("really")
      expect(response.body).to include("XXXX now")
      # The game name and coordinates survive masking because the embed was
      # extracted before the word list ran.
      expect(response.body).to include("turn 5")
    end

    it "renders a sector over a range of turns as an image once it is drawn" do
      slice = Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
      slice.attach_gif("gif-bytes")
      post_body = "watch [[game:epic|sector:2,2|turn:5..5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include(slice.file.signed_id)
      expect(response.body).to include('class="pe-embed__animation"')
    end

    it "links an animation straight to the public file" do
      allow(Rails.application.config.active_storage).to receive(:asset_host).and_return("https://assets.example.com")
      slice = Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
      slice.attach_gif("gif")
      FactoryBot.create(:forum_post, thread: thread, author: author, body: "[[game:epic|sector:2,2|turn:5..5]]")

      get forum_category_thread_path(category, thread)

      expect(Capybara.string(response.body).find(".pe-embed__animation")["src"])
        .to match(%r{\Ahttps://assets\.example\.com/sector-animations/3/\w{28}\.gif\z})
    end

    it "shows a preparing line for an animation that is not drawn yet" do
      Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
      post_body = "watch [[game:epic|sector:2,2|turn:5..5]]"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("Preparing the animation")
    end

    context "when embedded game data contains a backslash sequence" do
      it "renders a backslash sequence in a journaled command exactly as typed" do
        country = FactoryBot.create(:country, game: finished_game, name: "Freedonia")
        Command.create!(
          game: finished_game, country: country, sequence: 1, issued_at: Time.current, turn: 5,
          command: "probe \\` 2,2",
          output: Command.gzip(JSON.generate([]))
        )
        post_body = "PROSE-MARKER then [[game:epic|command:Freedonia:1]]"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        # The command is a player-typed value. A backslash followed by a backtick
        # must stay literal inside the embed's <code>. With a string-form gsub it
        # would read as a backreference that pastes everything before the placeholder
        # — the post's own prose — into the middle of the command block.
        expect(response.body).to include("<code>probe \\` 2,2</code>")
        expect(response.body).to_not include("<code>probe <p>PROSE-MARKER")
      end

      it "does not leak the embed placeholder token via a backslash-zero in a command" do
        country = FactoryBot.create(:country, game: finished_game, name: "Freedonia")
        Command.create!(
          game: finished_game, country: country, sequence: 1, issued_at: Time.current, turn: 5,
          command: "probe \\0 2,2",
          output: Command.gzip(JSON.generate([]))
        )
        FactoryBot.create(:forum_post, thread: thread, author: author,
                                       body: "[[game:epic|command:Freedonia:1]]")

        get forum_category_thread_path(category, thread)

        # With a string-form gsub, \0 in the command text would be replaced by the
        # placeholder itself (which starts "PEEMBEDTOKEN"), printing it inside the
        # output. Ensure the actual code keeps \0 literal, and no internal token leaks.
        expect(response.body).to include("<code>probe \\0 2,2</code>")
        expect(response.body).to_not include("PEEMBEDTOKEN")
      end

      # The map carries each country's name for its hover text and as a label,
      # taken from the game server's own country table rather than the Country
      # model, so no name rule applies to it. With a string-form gsub, the \` in
      # the name would paste the post's text into the attribute, and the quotes
      # in that text would close the attribute and add an event handler. Smart
      # punctuation curls quotes in ordinary text, so the post puts them in a
      # code span, where they stay straight.
      it "keeps a country name inside its attribute when the post's text has quotes" do
        rogue_game = FactoryBot.create(:game, name: "rogue", status: "finished", finished_at: Time.current)
        WorldSnapshot.capture!(
          game: rogue_game, turn: 5,
          tables: {
            "sect"  => [ { "xloc" => 2, "yloc" => 2, "owner" => 1, "effic" => 100 } ],
            "nat"   => [ { "cnum" => 1, "cname" => "Evil\\`", "xcap" => 2, "ycap" => 2 } ],
            "ship"  => [],
            "plane" => [],
            "land"  => [],
            "nuke"  => []
          }
        )
        post_body = %(`x" onmouseover="alert(1) y`\n\n[[game:rogue|sector:2,2|turn:5]])
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        page = Nokogiri::HTML5::Document.parse(response.body)
        countries = JSON.parse(page.at_css(".pe-embed")["data-world-map-countries-value"])
        expect(countries.dig("1", "name")).to eq("Evil\\`")
        expect(page.at_css(".pe-embed .pe-world__name").text).to eq("Evil\\`")
        expect(page.css(".pe-embed [onmouseover]")).to be_empty
      end
    end

    # Embed HTML is swapped in after the sanitizer, wherever its placeholder
    # appears in the rendered post. A poster who could write the placeholder
    # themselves could put an embed anywhere, including inside a link's href.
    it "leaves text shaped like an embed placeholder alone" do
      post_body = "[[game:epic|sector:2,2|turn:5]]\n\n[x](PEEMBEDTOKEN0X) and PEEMBEDTOKEN0X"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body.scan('<figure class="pe-embed"').size).to eq(1)
      expect(response.body).to include('<a href="PEEMBEDTOKEN0X">x</a> and PEEMBEDTOKEN0X')
    end

    # Deciding whether a reference sits inside code compares the reference's
    # position with the positions of the code in the post. Characters outside
    # ASCII take more than one byte, so if one side counts bytes and the other
    # counts characters, the two drift apart by the extra bytes before the
    # reference. Each post puts a reference inside a code span, where it must stay
    # literal, then a second reference right after, which must become an embed.
    context "when the post has multibyte characters before a reference" do
      it "places code and embeds correctly after accented words" do
        # Five accented letters, two bytes each: enough extra bytes to shift a
        # position past the end of the short code span.
        post_body = "Émile et Zoë ont pillé `Montréal à midi [[game:epic|sector:2,2|turn:5]]` " \
                    "[[game:epic|sector:2,2|turn:5]]"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include("<code>Montréal à midi [[game:epic|sector:2,2|turn:5]]</code>")
        expect(response.body.scan('<figure class="pe-embed"').size).to eq(1)
      end

      it "places code and embeds correctly after emoji" do
        # Each family emoji is 5 characters but 18 bytes. Three of them put 39
        # extra bytes before the code span, more than the span's own length, so
        # mixing bytes and characters moves the reference out of the span in
        # either direction.
        post_body = "👨‍👩‍👧👨‍👩‍👧👨‍👩‍👧 `[[game:epic|sector:2,2|turn:5]]` [[game:epic|sector:2,2|turn:5]]"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include("<code>[[game:epic|sector:2,2|turn:5]]</code>")
        expect(response.body.scan('<figure class="pe-embed"').size).to eq(1)
      end
    end

    # Each case below is one where CommonMark's answer to "is this code?" is
    # easy to get wrong without a full Markdown parser. The expected result is
    # what Commonmarker actually renders.
    context "when deciding whether a reference is inside Markdown code" do
      it "keeps a reference inside a fenced block within a blockquote as literal text" do
        post_body = "> ```\n> [[game:epic|sector:2,2|turn:5]]\n> ```"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include("[[game:epic|sector:2,2|turn:5]]")
        expect(response.body).to_not include("pe-embed")
      end

      it "keeps a reference inside a code span that wraps onto a second line as literal text" do
        post_body = "span ``a\nb [[game:epic|sector:2,2|turn:5]]`` end"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include("<code>a b [[game:epic|sector:2,2|turn:5]]</code>")
        expect(response.body).to_not include("pe-embed")
      end

      it "embeds a reference that follows a backslash-escaped backtick" do
        # \` is a literal backtick, so only `real` is code.
        post_body = "\\`not code [[game:epic|sector:2,2|turn:5]] `real`"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include('<figure class="pe-embed"')
      end

      it "embeds a reference between backtick runs of different lengths" do
        # A code span closes only on a run of exactly as many backticks as opened
        # it, so ``` ... `` is not code at all.
        post_body = "see ```x [[game:epic|sector:2,2|turn:5]] `` done"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include('<figure class="pe-embed"')
      end

      it "embeds a reference in a list item's second paragraph, indented four spaces" do
        # The item's content starts two columns in, so four spaces is a
        # continuation paragraph inside the item, not an indented code block.
        post_body = "- item\n\n    [[game:epic|sector:2,2|turn:5]]"
        FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

        get forum_category_thread_path(category, thread)

        expect(response.body).to include('<figure class="pe-embed"')
      end
    end

    # R-50
    context "when a post has more than one reference" do
      def embeds_and_text(body)
        FactoryBot.create(:forum_post, thread: thread, author: author, body: body)
        get forum_category_thread_path(category, thread)
        [ response.body.scan('<figure class="pe-embed"').size, response.body.scan("[[game:epic|sector:2,2|turn:5]]").size ]
      end

      it "embeds the first and leaves the others as text, resolving only that one" do
        expect(GameReferenceResolver).to receive(:new).once.and_call_original

        expect(embeds_and_text(([ "[[game:epic|sector:2,2|turn:5]]" ] * 3).join(" "))).to eq([ 1, 2 ])
      end

      it "leaves them all as text when the first can't be shown" do
        expect(GameReferenceResolver).to receive(:new).once.and_call_original

        expect(embeds_and_text("[[game:nowhere|sector:2,2|turn:5]] [[game:epic|sector:2,2|turn:5]]")).to eq([ 0, 1 ])
      end

      it "passes over one in code to embed the first that isn't" do
        expect(embeds_and_text("`[[game:epic|sector:2,2|turn:5]]` is [[game:epic|sector:2,2|turn:5]]")).to eq([ 1, 1 ])
        expect(response.body).to include("<code>[[game:epic|sector:2,2|turn:5]]</code>")
      end
    end

    # An embed is a figure with links of its own, so it can't go in an attribute or
    # inside another link.
    # R-50
    context "when a still map or a unit has been shown before" do
      before { allow(Rails).to receive(:cache).and_return(ActiveSupport::Cache::MemoryStore.new) }

      def show(tag)
        titled = FactoryBot.create(:forum_thread, category: category)
        FactoryBot.create(:forum_post, thread: titled, author: author, body: "Look: #{tag}")
        get forum_category_thread_path(category, titled)
        Nokogiri::HTML5(response.body).at_css(".pe-embed")&.to_html
      end

      def capture(game, turn, ship_owner: 1)
        WorldSnapshot.capture!(game: game, turn: turn, tables: {
          "sect" => [ { "xloc" => 2, "yloc" => 2, "owner" => 1, "effic" => 100 } ],
          "nat" => [ { "cnum" => 1, "cname" => "Freedonia" }, { "cnum" => 2, "cname" => "Sylvania" } ],
          "ship" => [ { "uid" => 12, "owner" => ship_owner, "xloc" => 2, "yloc" => 2 } ],
          "plane" => [], "land" => [], "nuke" => []
        })
      end

      it "shows the same thing again, in any post, without rebuilding the world" do
        game = FactoryBot.create(:game, name: "kept", status: "finished", finished_at: Time.current)
        capture(game, 1)
        allow(WorldSnapshot).to receive(:reconstruct).and_call_original

        [ "[[game:kept|sector:2,2|turn:1]]", "[[game:kept|unit:ship:12|turn:1]]" ].each do |tag|
          first = show(tag)
          expect(first).to include("Freedonia")
          expect(show(tag)).to eq(first)
        end
        expect(WorldSnapshot).to have_received(:reconstruct).twice
      end

      it "leaves one that can't be shown as text again without rebuilding the world" do
        game = FactoryBot.create(:game, name: "kept", status: "finished", finished_at: Time.current)
        capture(game, 1)
        allow(WorldSnapshot).to receive(:reconstruct).and_call_original

        2.times do
          expect(show("[[game:kept|unit:ship:99|turn:1]]")).to be_nil
          expect(response.body).to include("[[game:kept|unit:ship:99|turn:1]]")
        end
        expect(WorldSnapshot).to have_received(:reconstruct).once
      end

      it "shows nothing kept from a destroyed game once another has its name" do
        tag = "[[game:kept|unit:ship:12|turn:1]]"
        old = FactoryBot.create(:game, name: "kept", status: "finished", finished_at: Time.current)
        capture(old, 1)
        expect(show(tag)).to include("Freedonia")

        old.destroy!
        expect(show(tag)).to be_nil

        capture(FactoryBot.create(:game, name: "kept", status: "finished", finished_at: Time.current), 1, ship_owner: 2)
        expect(show(tag)).to include("Sylvania")
      end
    end

    context "when a reference is part of a link" do
      let(:tag) { "[[game:epic|sector:2,2|turn:5]]" }

      def post_with(body)
        FactoryBot.create(:forum_post, thread: thread, author: author, body: body)
        get forum_category_thread_path(category, thread)
        Capybara.string(response.body)
      end

      it "leaves one in the address as typed" do
        page = post_with("[click](https://example.com/#{tag}) after")

        expect(page).to have_no_css(".pe-embed")
        link = page.find("a", exact_text: "click")
        expect(CGI.unescape(link["href"])).to eq("https://example.com/#{tag}")
        expect(page).to have_css("p", exact_text: "click after")
      end

      it "leaves one in the title as typed" do
        page = post_with(%([click](https://example.com/ "see #{tag}") after))

        expect(page).to have_no_css(".pe-embed")
        expect(page.find("a", exact_text: "click")["title"]).to eq("see #{tag}")
        expect(page).to have_css("p", exact_text: "click after")
      end

      it "leaves one in the link's words as typed" do
        page = post_with("[see #{tag} here](https://example.com/) after")

        expect(page).to have_no_css(".pe-embed")
        expect(page).to have_css("a[href='https://example.com/']", exact_text: "see #{tag} here")
      end

      it "leaves one in a bare address as typed" do
        page = post_with("https://example.com/#{tag} after")

        expect(page).to have_no_css(".pe-embed")
        expect(page).to have_css("p", exact_text: "https://example.com/#{tag} after")
      end

      it "leaves one in an address that is defined apart from its link as typed" do
        page = post_with("[click][1] after\n\n[1]: https://example.com/#{tag}")

        expect(page).to have_no_css(".pe-embed")
        expect(CGI.unescape(page.find("a", exact_text: "click")["href"])).to eq("https://example.com/#{tag}")
      end

      # The space keeps Markdown from reading this as a link, until the reference
      # is swapped for a placeholder that has none.
      it "leaves one with a space in it as typed where an address would go" do
        country = FactoryBot.create(:country, game: finished_game, name: "Ur Kish")
        Command.create!(game: finished_game, country: country, sequence: 1, issued_at: Time.current, turn: 5,
                        command: "census", output: Command.gzip(JSON.generate([])))
        body = "[click](https://example.com/[[game:epic|command:Ur Kish:1]])"
        page = post_with(body)

        expect(page).to have_no_css(".pe-embed")
        expect(page).to have_css("p", exact_text: body)
      end

      it "still embeds one beside a link" do
        page = post_with("[click](https://example.com/) #{tag}")

        expect(page).to have_css(".pe-embed", count: 1)
        expect(page).to have_css("a[href='https://example.com/']", exact_text: "click")
      end
    end

    it "embeds a command whose country name contains a space" do
      country = FactoryBot.create(:country, game: finished_game, name: "Ur Kish")
      Command.create!(
        game: finished_game, country: country, sequence: 1, issued_at: Time.current, turn: 5,
        command: "census", output: Command.gzip(JSON.generate([]))
      )
      FactoryBot.create(:forum_post, thread: thread, author: author,
                                     body: "[[game:epic|command:Ur Kish:1]]")

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("<code>census</code>")
    end

    # R-47
    it "masks listed words in an embedded command and what it printed" do
      Word.create!(kind: :serious, word: "bastard")
      country = FactoryBot.create(:country, game: finished_game, name: "Freedonia")
      Command.create!(
        game: finished_game, country: country, sequence: 1, issued_at: Time.current, turn: 5, command: "bastard 5",
        output: Command.gzip(JSON.generate([ { kind: "data", runs: [ { text: "bastard is not a command" } ] } ]))
      )
      FactoryBot.create(:forum_post, thread: thread, author: author, body: "[[game:epic|command:Freedonia:1]]")

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("XXXXXXX 5", "XXXXXXX is not a command")
      expect(response.body).to_not include("bastard")
    end

    # References are swapped out before rendering, so a reference must never
    # contain a backtick: removing one would re-pair the backticks after it, and
    # a later reference could land inside a code span. A tag with a backtick in
    # it is not a reference, so it stays as the poster's text and its backtick
    # pairs up as ordinary Markdown.
    it "never puts an embed inside rendered code when a tag contains a backtick" do
      post_body = "[[game:epic|sector:2`,2|turn:5]] y `z [[game:epic|sector:2,2|turn:5]]`"
      FactoryBot.create(:forum_post, thread: thread, author: author, body: post_body)

      get forum_category_thread_path(category, thread)

      expect(response.body).to include("[[game:epic|sector:2<code>,2|turn:5]] y </code>")
      code_elements = response.body.scan(%r{<code>.*?</code>}m)
      expect(code_elements).to_not include(a_string_including("pe-embed"))
    end
  end

  # Posts are Markdown. Raw HTML is never rendered: a block of it is dropped
  # whole, a tag inside a paragraph is dropped while the words around it stay,
  # and anything that is not a well-formed tag is shown as literal text.
  # R-49
  describe "raw HTML in a post" do
    # The rendered body of the post just made, the last one on the thread page.
    def rendered_post(body)
      FactoryBot.create(:forum_post, thread: thread, author: author, body: body)
      get forum_category_thread_path(category, thread)
      response.body.scan(%r{<div class="pe-messages__body">(.*?)</div>}m).last.first
    end

    context "when a line starts an HTML block" do
      it "drops the block and the words inside it" do
        html = rendered_post("before\n\n<div>hidden words</div>\n\nafter")

        expect(html).to include("<p>before</p>", "<p>after</p>")
        expect(html).to_not include("hidden words", "<div")
      end

      it "drops a script block and its contents" do
        html = rendered_post("<script>alert(1)</script>")

        expect(html).to_not include("<script", "alert(1)")
      end

      it "drops an iframe" do
        html = rendered_post('<iframe src="https://evil.example"></iframe>')

        expect(html).to_not include("<iframe", "evil.example")
      end

      it "drops an svg with an onload handler" do
        html = rendered_post("<svg onload=alert(1)>")

        expect(html).to_not include("<svg", "onload")
      end
    end

    context "when a tag sits inside a paragraph" do
      it "drops the tags and keeps the words between them" do
        expect(rendered_post("keep <b>this</b> text")).to include("<p>keep this text</p>")
      end

      it "drops script tags, leaving what was between them as plain text" do
        html = rendered_post("hi <script>alert(1)</script> there")

        expect(html).to include("<p>hi alert(1) there</p>")
        expect(html).to_not include("<script")
      end

      it "drops an image with an event handler" do
        html = rendered_post("look <img src=x onerror=alert(1)> here")

        expect(html).to_not include("<img", "onerror")
      end

      it "drops a style attribute along with its tag" do
        html = rendered_post('a <span style="position:fixed">cover</span> b')

        expect(html).to include("<p>a cover b</p>")
        expect(html).to_not include("style")
      end
    end

    context "when the HTML is malformed" do
      it "shows a tag with no closing bracket as literal text" do
        html = rendered_post("text <b onmouseover=alert(1) more text")

        expect(html).to include("&lt;b onmouseover=alert(1) more text")
        expect(html).to_not include("<b")
      end

      it "drops a tag split across lines" do
        html = rendered_post("a <img\nsrc=x\nonerror=alert(1)> b")

        expect(html).to include("<p>a  b</p>")
        expect(html).to_not include("onerror")
      end

      it "drops a tag whose attribute quotes do not match" do
        html = rendered_post(%(<a href="x' onclick='alert(1)">hi</a>))

        expect(html).to include("<p>hi</p>")
        expect(html).to_not include("onclick")
      end

      it "shows a script tag nested inside a partial tag name as literal text" do
        html = rendered_post("<scr<script>ipt>alert(1)</script>")

        expect(html).to include("<p>&lt;script&gt;alert(1)</p>")
        expect(html).to_not include("<script")
      end

      it "shows a tag name broken by an invisible character as literal text" do
        html = rendered_post("<scr​ipt>alert(1)</script>")

        expect(html).to include("&lt;scr​ipt&gt;")
        expect(html).to_not include("<scr")
      end

      it "drops a comment wrapped around a tag" do
        html = rendered_post("<!--><img src=x onerror=alert(1)>-->")

        expect(html).to_not include("<img", "onerror")
      end

      it "shows entity-encoded tags as the literal text they spell" do
        html = rendered_post("&lt;script&gt;alert(1)&lt;/script&gt;")

        expect(html).to include("&lt;script&gt;alert(1)&lt;/script&gt;")
        expect(html).to_not include("<script")
      end
    end

    context "when markup appears somewhere Markdown allows it" do
      it "shows HTML inside a code span as literal code" do
        expect(rendered_post("`<b>bold</b>`")).to include("<code>&lt;b&gt;bold&lt;/b&gt;</code>")
      end

      it "empties the href of a Markdown link to a javascript: URL" do
        html = rendered_post("[click](javascript:alert(1))")

        expect(html).to include('<a href="">click</a>')
        expect(html).to_not include('href="javascript')
      end

      it "empties the href of an angle-bracket autolink to a javascript: URL" do
        html = rendered_post("<javascript:alert(1)>")

        expect(html).to_not include('href="javascript')
      end
    end
  end
end
