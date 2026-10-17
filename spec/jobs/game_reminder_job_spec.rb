require "rails_helper"

# R-28
RSpec.describe GameReminderJob, type: :job do
  let(:game) do
    FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current,
                              starts_at: 2.hours.from_now, reminder_offset_minutes: 60)
  end
  let(:user) { FactoryBot.create(:user, email_address: "player@example.com") }
  let!(:reservation) do
    FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
  end

  before do
    # Don't actually send mail or enqueue more jobs in the test
    mail_double = double(deliver_later: true)
    allow(GameMailer).to receive(:with).and_return(
      double(game_starting_soon: mail_double)
    )
  end

  it "sends a reminder to each active reservation without reminded_at" do
    described_class.perform_now(game)

    expect(GameMailer).to have_received(:with).with(reservation: reservation)
    expect(reservation.reload.reminded_at).to be_present
  end

  it "does not send to a reservation that was already reminded" do
    reservation.update!(reminded_at: Time.current)

    described_class.perform_now(game)

    expect(GameMailer).not_to have_received(:with)
  end

  it "does not send to a cancelled reservation" do
    reservation.cancel!

    described_class.perform_now(game)

    expect(GameMailer).not_to have_received(:with)
  end

  it "running twice sends one email" do
    described_class.perform_now(game)
    described_class.perform_now(game)

    expect(GameMailer).to have_received(:with).exactly(1).times
  end

  it "does nothing if the game has already started" do
    game.update!(starts_at: 1.hour.ago)

    described_class.perform_now(game)

    expect(GameMailer).not_to have_received(:with)
    expect(reservation.reload.reminded_at).to be_nil
  end
end
