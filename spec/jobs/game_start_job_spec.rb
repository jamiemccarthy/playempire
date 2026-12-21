require "rails_helper"

# R-29
RSpec.describe GameStartJob, type: :job do
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current,
                              starts_at: 1.minute.ago)
  end
  let(:user) { FactoryBot.create(:user) }
  let!(:country) do
    FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1",
                                capital_x: 32, capital_y: 12)
  end
  let!(:reservation) do
    FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
  end

  before do
    # Stub the gateway calls CountryClaim makes
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1" })
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command)
      .and_return({ "lines" => [], "prompt" => { "type" => "command" } })
  end

  it "converts a reservation into a claimed country" do
    described_class.perform_now(game)

    expect(country.reload).to have_attributes(user: user, name: "Freedonia")
  end

  it "sets the game to running" do
    described_class.perform_now(game)

    expect(game.reload).to be_running
  end

  it "starts the game even with no reservations" do
    reservation.destroy!

    described_class.perform_now(game)

    expect(game.reload).to be_running
  end

  it "starts the game even if a claim fails" do
    allow(CountryClaim).to receive(:new).and_raise(CountryClaim::Error, "name rejected")

    described_class.perform_now(game)

    expect(game.reload).to be_running
    expect(country.reload.user_id).to be_nil
  end

  it "does nothing if the game is not pending" do
    game.update!(status: "running")

    described_class.perform_now(game)

    # Country was not claimed
    expect(country.reload.user_id).to be_nil
  end

  it "does nothing if starts_at has not passed" do
    game.update!(starts_at: 1.hour.from_now)

    described_class.perform_now(game)

    expect(game.reload).to be_pending
    expect(country.reload.user_id).to be_nil
  end
end

# R-151
RSpec.describe GameStartJob, "mailing players", type: :job do
  include ActiveJob::TestHelper

  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current, starts_at: 1.minute.ago)
  end
  let(:ada) { FactoryBot.create(:user) }
  let(:bea) { FactoryBot.create(:user) }

  before do
    FactoryBot.create(:country, game: game, user: nil, number: 1, name: "Country1", capital_x: 32, capital_y: 12)
    allow(EmpireGateway).to receive(:open_session).and_return({ "id" => "sess-1" })
    allow(EmpireGateway).to receive(:close_session).and_return(true)
    allow(EmpireGateway).to receive(:run_command).and_return({ "lines" => [], "prompt" => { "type" => "command" } })
  end

  it "mails each player with an active reservation that the game started, once" do
    FactoryBot.create(:game_reservation, game: game, user: ada, country_name: "Freedonia")
    FactoryBot.create(:game_reservation, game: game, user: bea, country_name: "Sylvania").cancel!

    expect { described_class.perform_now(game) }
      .to have_enqueued_mail(GameMailer, :game_started).once
    expect { described_class.perform_now(game) }.not_to have_enqueued_mail(GameMailer, :game_started)
  end

  it "mails no one for a game that isn't due" do
    FactoryBot.create(:game_reservation, game: game, user: ada, country_name: "Freedonia")
    game.update!(starts_at: 1.hour.from_now)

    expect { described_class.perform_now(game) }.not_to have_enqueued_mail(GameMailer, :game_started)
  end
end
