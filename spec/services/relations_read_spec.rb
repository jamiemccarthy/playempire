require "rails_helper"

RSpec.describe RelationsRead, type: :service do
  let(:game) { FactoryBot.create(:game) }
  let(:freedonia) { FactoryBot.create(:country, game: game, number: 1, name: "Freedonia") }
  let!(:sylvania) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania") }
  let!(:erewhon) { FactoryBot.create(:country, game: game, number: 3, name: "Erewhon") }

  # A relat record as EmpireGateway.relations returns it to Rails (parsed
  # JSON, so string keys). `relations` is indexed by country number.
  def relat_record(uid, relations)
    { "uid" => uid, "timestamp" => 1, "relations" => relations }
  end

  def relation_row(uid, allies: {}, hosts: [])
    # The gateway decodes each relation to its name before the JSON leaves it.
    row = Array.new(6, "neutral")
    allies.each_key { |cnum| row[cnum] = "allied" }
    hosts.each { |cnum| row[cnum] = "hostile" }
    relat_record(uid, row)
  end

  def stub_empire(records)
    session = { "id" => "sess-1" }
    allow(EmpireGateway).to receive(:open_session).and_return(session)
    allow(EmpireGateway).to receive(:relations).and_return(records)
    allow(EmpireGateway).to receive(:close_session).and_return(true)
  end

  describe ".allies" do
    it "returns the countries the sender is allied with, opened through a deity session" do
      stub_empire([ relation_row(1, allies: { 2 => true }),
                    relation_row(2, allies: { 1 => true }),
                    relation_row(3) ])

      expect(RelationsRead.allies(game: game, sender: freedonia)).to contain_exactly(sylvania)

      expect(EmpireGateway).to have_received(:open_session).with(
        game: game.name, country: Game::DEITY_NAME, password: game.deity_login_password, deity: true
      )
    end

    it "never lists the sender as its own ally" do
      stub_empire([ relation_row(1, allies: { 1 => true, 2 => true }) ])

      expect(RelationsRead.allies(game: game, sender: freedonia)).not_to include(freedonia)
    end

    it "returns an empty set when the sender is allied with nobody" do
      stub_empire([ relation_row(1), relation_row(2), relation_row(3) ])

      expect(RelationsRead.allies(game: game, sender: freedonia)).to be_empty
    end

    # Against Empire's real relations table, recorded from a game in which
    # one country has declared an alliance with another.
    it "finds an alliance Empire records, read through the deity's relations table" do
      replies = EmpireReplies.use(self, "relations_read/declared_alliance") do |world|
        world.country("Allying", "break")
        world.country("Ally", "break")
        world.country("Bystander", "break")
        world.country("Allying", "declare alliance Ally")
      end
      # A game of its own, so the countries above can't hold the numbers the
      # recording world gave these.
      recorded_game = FactoryBot.create(:game)
      allying, ally, bystander = %w[Allying Ally Bystander].map do |name|
        FactoryBot.create(:country, game: recorded_game, number: replies.country_number(name), name: name)
      end

      expect(RelationsRead.allies(game: recorded_game, sender: allying)).to contain_exactly(ally)
      expect(RelationsRead.allies(game: recorded_game, sender: bystander)).to be_empty
    end

    it "returns an empty set when the gateway is down, rather than raising" do
      allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable.new("down"))

      expect(RelationsRead.allies(game: game, sender: freedonia)).to be_empty
    end

    it "closes the deity session even after a failed read" do
      session = { "id" => "sess-1" }
      allow(EmpireGateway).to receive(:open_session).and_return(session)
      allow(EmpireGateway).to receive(:relations).and_raise(EmpireGateway::Unavailable.new("down"))
      allow(EmpireGateway).to receive(:close_session).and_return(true)

      RelationsRead.allies(game: game, sender: freedonia)

      expect(EmpireGateway).to have_received(:close_session).with(game: game.name, session_id: "sess-1")
    end
  end
end
