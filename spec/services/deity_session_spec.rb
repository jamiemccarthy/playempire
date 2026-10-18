require "rails_helper"

# R-71
RSpec.describe DeitySession, type: :service do
  let(:game) { FactoryBot.create(:game, name: "alpha") }

  before do
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "deity-1" })
    allow(EmpireGateway).to receive(:close_session)
  end

  def lock_columns = game.reload.slice(:deity_locked_until, :deity_lock_token).values

  it "holds the game's lock while the block runs, and releases it after closing" do
    seen = nil

    DeitySession.open(game) do |session|
      seen = session
      expect(game.reload.deity_locked_until).to be_within(1.second).of(DeitySession::HOLD.from_now)
      expect(game.deity_lock_token).to be_present
    end

    expect(seen).to eq("id" => "deity-1")
    expect(EmpireGateway).to have_received(:open_session)
      .with(game: "alpha", country: Game::DEITY_NAME, password: game.deity_login_password, deity: true)
    expect(EmpireGateway).to have_received(:close_session).with(game: "alpha", session_id: "deity-1")
    expect(lock_columns).to eq([ nil, nil ])
  end

  it "makes a second caller wait while the first holds the lock, without opening a session" do
    DeitySession.open(game) do
      expect { DeitySession.open(game, wait: 0) { raise "never runs" } }.to raise_error(DeitySession::Busy)
    end

    expect(EmpireGateway).to have_received(:open_session).once
    expect(EmpireGateway).to have_received(:close_session).once
  end

  it "lets the next caller in once the first has released" do
    DeitySession.open(game) { nil }

    expect { DeitySession.open(game, wait: 0) { nil } }.not_to raise_error
  end

  it "releases the lock and closes the session when the block raises" do
    expect { DeitySession.open(game) { raise EmpireGateway::Unavailable, "down" } }
      .to raise_error(EmpireGateway::Unavailable)

    expect(EmpireGateway).to have_received(:close_session)
    expect(lock_columns).to eq([ nil, nil ])
  end

  it "releases the lock when the session can't be opened" do
    allow(EmpireGateway).to receive(:open_session).and_raise(EmpireGateway::Unavailable, "down")

    expect { DeitySession.open(game) { nil } }.to raise_error(EmpireGateway::Unavailable)

    expect(EmpireGateway).not_to have_received(:close_session)
    expect(lock_columns).to eq([ nil, nil ])
  end

  it "takes over a lock whose holder never released it once its hold has run out" do
    game.update_columns(deity_locked_until: 1.second.ago, deity_lock_token: "crashed-holder")

    expect { DeitySession.open(game, wait: 0) { nil } }.not_to raise_error
    expect(lock_columns).to eq([ nil, nil ])
  end

  it "never releases a lock another holder has since taken" do
    DeitySession.open(game, hold: 1.minute) do
      game.update_columns(deity_locked_until: 1.minute.from_now, deity_lock_token: "someone-else")
    end

    expect(game.reload.deity_lock_token).to eq("someone-else")
  end

  it "keeps the lock per game" do
    other = FactoryBot.create(:game, name: "beta")

    DeitySession.open(game) do
      expect { DeitySession.open(other, wait: 0) { nil } }.not_to raise_error
    end
  end

  it "is a kind of gateway error, so callers that degrade on one degrade on the other" do
    expect(DeitySession::Busy.ancestors).to include(EmpireGateway::Error)
  end
end
