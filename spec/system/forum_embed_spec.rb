require "rails_helper"

# The end-to-end check for forum embeds. The request specs already assert
# the embed markup in a response body; these drive a real browser over a forum
# thread whose post resolves game references, so the page itself renders the
# embed, compose→see works across the redirect, and the visibility rule holds
# end to end.
RSpec.describe "Game-reference embeds render in a browser", type: :system do
  let(:category) { FactoryBot.create(:forum_category, name: "Strategy") }
  let(:author) { FactoryBot.create(:user) }
  let!(:thread) do
    FactoryBot.create(:forum_thread, category: category, author: author, title: "Openers")
  end
  let(:finished_game) do
    FactoryBot.create(:game, name: "epic", status: "finished", finished_at: Time.current)
  end

  # One finished turn of a world: a sector owned at (2,2) and a country to name
  # in the ownership chart, so the sector embed renders fully.
  def capture_finished_world
    WorldSnapshot.capture!(
      game: finished_game, turn: 5,
      tables: {
        "sect"  => [ { "xloc" => 2, "yloc" => 2, "owner" => 1, "effic" => 100 } ],
        "nat"   => [ { "cnum" => 1, "cname" => "Freedonia" } ],
        "ship"  => [], "plane" => [], "land" => [], "nuke" => []
      }
    )
  end

  it "renders a finished game's sector embed on a public read, signed out" do
    capture_finished_world
    FactoryBot.create(:forum_post, thread: thread, author: author,
                                   body: "the pivot was [[game:epic|sector:2,2@5]]")

    visit forum_category_thread_path(category, thread)

    expect(page).to have_css("figure.pe-embed")
    expect(page).to have_text(/around \(2, 2\)/i)
    expect(page).to have_text("turn 5")
    expect(page).to have_css("figure.pe-embed .pe-world__sector[data-owner='1']")
    # The embed replaces the reference; the tag's own markup must not leak out.
    expect(page).to have_no_text("[[game:epic|sector:2,2@5]]")
  end

  it "renders a cached slice embed as an image to the gated endpoint" do
    capture_finished_world
    slice = Slice.create!(game: finished_game, centre_x: 2, centre_y: 2, turn_from: 5, turn_to: 5)
    slice.file.attach(io: StringIO.new("gif-bytes"), filename: "slice.gif", content_type: "image/gif")
    FactoryBot.create(:forum_post, thread: thread, author: author,
                                   body: "watch [[game:epic|slice:2,2@5..5]]")

    visit forum_category_thread_path(category, thread)

    img = page.find("img.pe-embed__slice", visible: :all)
    expect(img["src"]).to match(%r{/games/epic/slices/\d+})
    expect(page).to have_text("turns 5")
  end

  it "shows a player the embed they just posted, after the browser round-trip" do
    capture_finished_world

    sign_in_as(author)
    visit forum_category_thread_path(category, thread)
    within(".pe-messages__compose") do
      fill_in "Body", with: "our reply [[game:epic|sector:2,2@5]]"
      click_button "Post"
    end

    # The redirect back to the thread carries the new post and its embed.
    expect(page).to have_text("our reply")
    expect(page).to have_css("figure.pe-embed")
    expect(page).to have_text(/around \(2, 2\)/i)
  end

  it "keeps a running game's reference as literal text for a signed-in player" do
    running = FactoryBot.create(:game, name: "live", status: "running")
    WorldSnapshot.capture!(
      game: running, turn: 1,
      tables: { "sect" => [ { "xloc" => 0, "yloc" => 0, "owner" => 1 } ],
                "nat" => [], "ship" => [], "plane" => [], "land" => [], "nuke" => [] }
    )
    FactoryBot.create(:forum_post, thread: thread, author: author,
                                   body: "[[game:live|sector:0,0]]")

    sign_in_as(author)
    visit forum_category_thread_path(category, thread)

    # The visibility rule leaves the tag as text; no embed leaks a live game.
    expect(page).to have_text("[[game:live|sector:0,0]]")
    expect(page).to have_no_css("figure.pe-embed")
  end

  it "keeps a reference to an unknown game as literal text" do
    FactoryBot.create(:forum_post, thread: thread, author: author,
                                   body: "see [[game:nope|sector:1,1]]")

    visit forum_category_thread_path(category, thread)

    expect(page).to have_text("[[game:nope|sector:1,1]]")
    expect(page).to have_no_css("figure.pe-embed")
  end
end
