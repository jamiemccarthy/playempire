require "rails_helper"

RSpec.describe "Pane reads held to a share of the web threads", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia") }
  let(:slots) { GatewayReadSlots::SEMAPHORE }

  before do
    ActionController::Base.cache_store.clear
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1", "phase" => "playing", "awaiting" => "command" })
    allow(EmpireGateway).to receive_messages(sector_map: [], news: [], own_relations: [], run_command: { "lines" => [] })
    allow(EmpireGateway).to receive(:nation).and_return({ "country" => {}, "ships" => [], "planes" => [], "land" => [], "nukes" => [] })
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  # R-122
  it "leaves at least two of the web threads free of pane reads" do
    threads = Integer(ENV.fetch("RAILS_MAX_THREADS", 3))
    expect(GatewayReadSlots::SLOTS).to eq([ threads - GatewayReadSlots::RESERVED_THREADS, 2 ].max)
  end

  # R-122
  describe "with every slot taken" do
    # try_acquire rather than acquire, so a slot some earlier read never gave
    # back fails here instead of waiting forever.
    around do |example|
      raise "a pane read kept its slot" unless slots.try_acquire(GatewayReadSlots::SLOTS)

      begin
        example.run
      ensure
        slots.release(GatewayReadSlots::SLOTS)
      end
    end

    it "answers each pane at once without reading, leaving it as it is" do
      get game_map_path(game), headers: { "Turbo-Frame" => "map-pane" }
      expect(response).to have_http_status(:no_content)

      get game_nation_path(game), headers: { "Turbo-Frame" => "nation-pane" }
      expect(response).to have_http_status(:no_content)

      get game_news_relations_path(game), headers: { "Turbo-Frame" => "news-relations-pane" }
      expect(response).to have_http_status(:no_content)

      post game_route_preview_path(game), params: { from_x: 0, from_y: 0, to_x: 4, to_y: 2 }, as: :json
      expect(response.parsed_body).to eq({ "path" => nil })

      expect(EmpireGateway).not_to have_received(:sector_map)
      expect(EmpireGateway).not_to have_received(:nation)
      expect(EmpireGateway).not_to have_received(:news)
      expect(EmpireGateway).not_to have_received(:run_command)
    end

    it "still takes the player's commands" do
      allow(EmpireGateway).to receive(:send_line)

      post game_play_input_path(game), params: { command: { line: "census" } }

      expect(EmpireGateway).to have_received(:send_line)
    end
  end

  # R-122
  it "gives the slot back after a read, and after a read that fails" do
    get game_map_path(game), headers: { "Turbo-Frame" => "map-pane" }
    expect(slots.available_permits).to eq(GatewayReadSlots::SLOTS)

    allow(EmpireGateway).to receive(:sector_map).and_raise(EmpireGateway::Unavailable, "restarting")
    get game_map_path(game), headers: { "Turbo-Frame" => "map-pane" }
    expect(slots.available_permits).to eq(GatewayReadSlots::SLOTS)
  end
end
