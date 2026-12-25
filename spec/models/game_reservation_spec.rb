require "rails_helper"

RSpec.describe GameReservation, type: :model do
  let(:game) { FactoryBot.create(:game, name: "alpha", status: "pending", set_up_at: Time.current) }
  let(:user) { FactoryBot.create(:user) }

  # R-27
  describe "validations" do
    it "is valid with a game, user, and a well-formed country name" do
      reservation = GameReservation.new(game: game, user: user, country_name: "Freedonia")
      expect(reservation).to be_valid
    end

    it "accepts single spaces and squishes stray ones" do
      reservation = GameReservation.new(game: game, user: user, country_name: " New  Freedonia ")
      expect(reservation).to be_valid
      expect(reservation.country_name).to eq("New Freedonia")
    end

    it "rejects a hyphen or underscore" do
      reservation = GameReservation.new(game: game, user: user, country_name: "Free-donia")
      expect(reservation).not_to be_valid
      expect(reservation.errors[:country_name]).to be_present
    end

    it "rejects a name starting with a digit" do
      reservation = GameReservation.new(game: game, user: user, country_name: "7 Seas")
      expect(reservation).not_to be_valid
    end

    it "rejects a name longer than Country::NAME_LENGTH" do
      reservation = GameReservation.new(game: game, user: user, country_name: "A" * (Country::NAME_LENGTH + 1))
      expect(reservation).not_to be_valid
    end

    it "rejects the deity's name" do
      reservation = GameReservation.new(game: game, user: user, country_name: "POGO")
      expect(reservation).not_to be_valid
      expect(reservation.errors[:country_name]).to include("is reserved")
    end

    it "rejects a name with a word that begins with a listed one, and can still be cancelled if it is listed later" do
      kept = GameReservation.create!(game: game, user: user, country_name: "New Darnia")
      Word.create!(kind: :replaceable, word: "darn")
      reservation = GameReservation.new(game: game, user: FactoryBot.create(:user), country_name: "Old Darnland")

      expect(reservation).not_to be_valid
      expect(reservation.errors[:country_name]).to eq([ "is not allowed. Choose a different one." ])
      expect { kept.cancel! }.to change(kept, :active?).to(false)
    end

    it "rejects a name already used by a country in the same game" do
      FactoryBot.create(:country, game: game, name: "Freedonia", number: 1)
      reservation = GameReservation.new(game: game, user: user, country_name: "Freedonia")
      expect(reservation).not_to be_valid
      expect(reservation.errors[:country_name]).to include("is already taken")
    end

    it "rejects a name already reserved in the same game" do
      FactoryBot.create(:game_reservation, game: game, country_name: "Freedonia")
      reservation = GameReservation.new(game: game, user: user, country_name: "Freedonia")
      expect(reservation).not_to be_valid
    end

    it "allows a name from a cancelled reservation" do
      existing = FactoryBot.create(:game_reservation, game: game, country_name: "Freedonia")
      existing.cancel!

      reservation = GameReservation.new(game: game, user: user, country_name: "Freedonia")
      expect(reservation).to be_valid
    end
  end

  # R-27
  describe "uniqueness" do
    it "prevents a user from reserving twice in the same game" do
      FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")

      reservation = GameReservation.new(game: game, user: user, country_name: "Ruritania")
      expect(reservation).not_to be_valid
      expect(reservation.errors[:game_id]).to be_present
    end

    it "allows a user to reserve again after cancelling" do
      FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia").cancel!

      reservation = GameReservation.new(game: game, user: user, country_name: "Ruritania")
      expect(reservation).to be_valid
    end

    it "allows the same user to reserve in different games" do
      other_game = FactoryBot.create(:game, name: "beta", status: "pending", set_up_at: Time.current)
      FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")

      reservation = GameReservation.new(game: other_game, user: user, country_name: "Freedonia")
      expect(reservation).to be_valid
    end
  end

  describe "scopes" do
    it ".active excludes cancelled reservations" do
      active = FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      cancelled = FactoryBot.create(:game_reservation, game: game, user: FactoryBot.create(:user), country_name: "Ruritania")
      cancelled.cancel!

      expect(GameReservation.active).to include(active)
      expect(GameReservation.active).not_to include(cancelled)
    end

    it ".pending_reminder returns active reservations without reminded_at" do
      unreminded = FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      reminded = FactoryBot.create(:game_reservation, game: game, user: FactoryBot.create(:user), country_name: "Ruritania", reminded_at: Time.current)

      expect(GameReservation.pending_reminder).to include(unreminded)
      expect(GameReservation.pending_reminder).not_to include(reminded)
    end
  end

  # R-27
  describe "#cancel!" do
    it "sets cancelled_at" do
      reservation = FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      expect { reservation.cancel! }.to change { reservation.cancelled_at }.from(nil)
    end

    it "makes the reservation inactive" do
      reservation = FactoryBot.create(:game_reservation, game: game, user: user, country_name: "Freedonia")
      reservation.cancel!
      expect(reservation).not_to be_active
    end
  end
end
