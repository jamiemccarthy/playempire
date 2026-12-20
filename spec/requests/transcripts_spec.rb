require "rails_helper"

# What an open play page asks for after its websocket reconnects.
RSpec.describe "Transcripts", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:sessions) { [] }

  before { allow(EmpireGateway).to receive(:sessions).with(game: "alpha") { sessions } }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  def missed_after(position)
    get game_play_transcript_path(game, after: position), as: :json
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  # R-138
  describe "the text after a position" do
    before { sign_in }

    it "is the lines saved since, as a reload would show them, and the position they end at" do
      first = Scrollback.append!(country: country, text: "> census\n")
      second = Scrollback.append!(country: country, text: "Sector 2,0 is <b>yours</b>\n")

      missed = missed_after(first.end)

      expect(missed).to include("from" => first.end, "to" => second.end)
      lines = Capybara.string(missed["lines"])
      expect(lines).to have_css(".pe-transcript__line", count: 1, text: "Sector 2,0 is <b>yours</b>")
      expect(lines).to have_css("button.pe-transcript__coord", text: "2,0")
    end

    it "is nothing when the page has it all" do
      saved = Scrollback.append!(country: country, text: "> census\n")

      expect(missed_after(saved.end)).to include("to" => saved.end, "lines" => nil)
    end

    it "is nothing before anything was saved" do
      expect(missed_after(0)).to include("from" => 0, "to" => 0, "lines" => nil)
    end

    it "is everything when the position is past the end" do
      saved = Scrollback.append!(country: country, text: "> census\n")

      expect(missed_after(9_999)).to include("from" => 0, "to" => saved.end, "lines" => a_string_including("census"))
    end
  end

  # R-138
  describe "the prompt" do
    before { sign_in }

    it "carries an open question, with the BTU count" do
      sessions << { "id" => "deity", "country" => "Freedonia", "deity" => true, "awaiting" => "command" }
      sessions << { "id" => "other", "country" => "Sylvania", "awaiting" => "argument", "question" => "Secret? " }
      sessions << { "id" => "s", "country" => "Freedonia", "deity" => false, "awaiting" => "argument",
                    "question" => "Number of civs? ", "command" => "move", "btus" => 40 }

      prompt = missed_after(0)["prompt"]

      expect(prompt).to include("type" => "argument", "text" => "Number of civs? ")
      expect(prompt["html"]).to include('id="empire-prompt"').and include("Move in progress")
      expect(prompt["btus"]).to include("40 BTU")
      expect(prompt["open_question"]).to include("Number of civs?")
    end

    it "has no question at a command prompt" do
      sessions << { "id" => "s", "country" => "Freedonia", "awaiting" => "command", "btus" => 40 }

      expect(missed_after(0)["prompt"]).to include("type" => "command", "open_question" => nil)
    end

    it "is left out, and no session opened, when none is open, one is busy, or the gateway is down" do
      expect(EmpireGateway).not_to receive(:open_session)
      expect(missed_after(0)["prompt"]).to be_nil

      sessions << { "id" => "s", "country" => "Freedonia", "awaiting" => nil }
      expect(missed_after(0)["prompt"]).to be_nil

      allow(EmpireGateway).to receive(:sessions).and_raise(EmpireGateway::Unavailable, "down")
      saved = Scrollback.append!(country: country, text: "> census\n")
      expect(missed_after(0)).to include("to" => saved.end, "lines" => a_string_including("census"), "prompt" => nil)
    end
  end

  # R-139
  describe "the panes" do
    before do
      allow(EmpireGateway).to receive(:open_session)
        .and_return({ "id" => "s", "country" => "Freedonia", "phase" => "playing", "awaiting" => "command" })
      sign_in
    end

    def shown_on_the_page(id)
      get game_play_path(game)
      Nokogiri::HTML5(response.body).at_css("##{id}")&.to_html
    end

    it "are what a reload shows, for every element on the page that only a broadcast updates" do
      game.update!(turn: 7, next_update_at: 10.minutes.from_now)
      country.update!(starvation_output: "2,0 will starve 10 people\n", starvation_turn: 7, broke_sanctuary_at: Time.current)
      CommandJournal.record(game: game, country: country, sequence: 1, issued_at: Time.current, command: "budget",
                            output: [ { "kind" => "data", "runs" => [ { "text" => "Budget text" } ] } ])

      panes = missed_after(0)["panes"]

      expect(panes.keys).to contain_exactly("game-clock", "warnings-pane", "budget-pane", "checklist-pane",
                                            "command-help-standing", "messages-unread-count")
      panes.each do |id, html|
        expect(Nokogiri::HTML5.fragment(html).at_css("##{id}").to_html).to eq(shown_on_the_page(id)), id
      end
      expect(panes["warnings-pane"]).to include("will starve")
      expect(panes["budget-pane"]).to include("Budget text")
    end

    it "ask Empire for nothing" do
      expect(EmpireGateway).not_to receive(:open_session)
      expect(EmpireGateway).not_to receive(:send_line)

      expect(missed_after(0)["panes"]).to be_present
    end

    it "are the player's own country's" do
      other = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania",
                                          starvation_output: "4,4 will starve 99 people\n", starvation_turn: 3)
      expect(other).to be_starving

      expect(missed_after(0)["panes"]["warnings-pane"]).to include("(none)")
    end
  end

  # R-138
  it "shows a player only their own country's text" do
    other = FactoryBot.create(:country, game: game, number: 2, name: "Sylvania")
    Scrollback.append!(country: other, text: "secret plans\n")
    sign_in

    expect(missed_after(0)["lines"]).to be_nil
  end

  it "refuses someone with no country in the game, and someone signed out" do
    get game_play_transcript_path(game), as: :json
    expect(response).to redirect_to(new_session_path)

    country.update!(user: FactoryBot.create(:user))
    sign_in
    get game_play_transcript_path(game), as: :json
    expect(response).to have_http_status(:redirect)
  end
end
