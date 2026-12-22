require "rails_helper"

RSpec.describe GameMailer, type: :mailer do
  # R-151
  describe "#game_started" do
    let(:game) { FactoryBot.create(:game, name: "alpha", status: "running", starts_at: 1.minute.ago) }
    let(:ada) { FactoryBot.create(:user) }
    let!(:reservation) { FactoryBot.create(:game_reservation, game: game, user: ada, country_name: "Freedonia") }

    it "names the player's country and links to the play page" do
      FactoryBot.create(:country, game: game, number: 1, name: "Freedonia", user: ada)

      mail = GameMailer.with(reservation: reservation).game_started

      expect(mail.to).to eq([ ada.email_address ])
      expect(mail.subject).to eq("alpha has started")
      expect(mail.text_part.body.to_s).to include("You're playing Freedonia.")
      expect(mail.text_part.body.to_s).to match(%r{https?://[^/\s]+/games/alpha/play\b})
      expect(mail.html_part.body.to_s).to match(%r{href="https?://[^/"]+/games/alpha/play"})
    end

    it "says how to join when the reserved country couldn't be set up" do
      mail = GameMailer.with(reservation: reservation).game_started

      expect(mail.text_part.body.to_s).to include("The country you reserved, Freedonia, couldn't be set up for you")
      expect(mail.text_part.body.to_s).to match(%r{https?://[^/\s]+/games/alpha\s*\z})
    end
  end

  # R-155
  describe "#game_called_off" do
    it "says the game won't be played, why, and which country was reserved, and links the games list" do
      game = FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current, ending_reason: "Nobody came")
      ada = FactoryBot.create(:user)
      reservation = FactoryBot.create(:game_reservation, game: game, user: ada, country_name: "Freedonia")

      mail = GameMailer.with(reservation: reservation).game_called_off

      expect(mail.to).to eq([ ada.email_address ])
      expect(mail.subject).to eq("alpha won't be played")
      [ mail.text_part.body.to_s, mail.html_part.body.to_s ].each do |body|
        expect(body).to include("ended before it started").and include("Nobody came").and include("Freedonia")
        expect(body).not_to include(ada.email_address)
      end
      expect(mail.text_part.body.to_s).to match(%r{https?://[^/\s]+/games\s*\z})
      expect(mail.html_part.body.to_s).to match(%r{href="https?://[^/"]+/games"})
    end
  end

  # R-164
  describe "the mails about an idle game" do
    let(:creator) { FactoryBot.create(:user) }
    let(:game) do
      FactoryBot.create(:game, name: "alpha", status: "running", created_by: creator,
                               set_up_at: Time.utc(2026, 11, 1, 12), idle_warned_at: Time.utc(2026, 11, 8, 12))
    end

    def bodies(mail) = [ mail.text_part.body.to_s, mail.html_part.body.to_s ]

    it "warns the creator when the game will end, and that one command keeps it going" do
      mail = GameMailer.with(game: game).idle_warning

      expect(mail.to).to eq([ creator.email_address ])
      expect(mail.subject).to eq("alpha will end soon unless someone plays")
      expect(bodies(mail)).to all(include("since it started at 2026-11-01T12:00:00Z")
        .and(include("ended at 2026-11-11T12:00:00Z")).and(include("One command from any player")).and(include("/games/alpha")))
    end

    it "tells the creator it has ended, why, and where to see it" do
      game.update!(status: "finished", finished_at: Time.current, ending_reason: "Nobody gave a command for 10 days.")
      mail = GameMailer.with(game: game).idled_out

      expect(mail.to).to eq([ creator.email_address ])
      expect(mail.subject).to eq("alpha has ended")
      expect(bodies(mail)).to all(include("Nobody gave a command for 10 days.").and(include("/games/alpha")).and(include("/games/new")))
    end
  end

  # R-135
  describe "#game_finished" do
    let(:game) do
      FactoryBot.create(:game, name: "alpha", status: "finished", finished_at: Time.current, turn: 42,
                               ending_reason: "Scheduled end reached at 2026-11-25T12:00:00Z",
                               standings: standings)
    end
    let(:standings) do
      [
        { number: 1, name: "Freedonia", sectors: 31, civilians: 12_345, military: 678, money: 31_250,
          tech: 12.35, research: 3.5, education: 8.25, happiness: 4.0,
          ships: 5, planes: 2, land_units: 3, nukes: 1 },
        { number: 2, name: "Sylvania", sectors: 9, civilians: 2_100, military: 40, money: 900,
          tech: 1.0, research: 0.0, education: 0.0, happiness: 0.0,
          ships: 0, planes: 0, land_units: 0, nukes: 0 }
      ]
    end
    let(:ada) { FactoryBot.create(:user, display_name: "Ada") }
    let(:nameless) { FactoryBot.create(:user, display_name: nil) }
    let!(:freedonia) { FactoryBot.create(:country, game: game, number: 1, name: "Freedonia", user: ada) }
    let!(:sylvania) { FactoryBot.create(:country, game: game, number: 2, name: "Sylvania", user: nameless) }

    # The host is whatever the mailer's default_url_options hold when the
    # example runs, which browser specs change; the path is what matters.
    let(:game_link) { %r{https?://[^/"\s]+/games/alpha\b} }

    def text_of(mail) = mail.text_part.body.to_s
    def html_of(mail) = mail.html_part.body.to_s

    it "tells the player why the game ended, how they placed, and every country's final stats" do
      mail = GameMailer.with(country: sylvania).game_finished
      text = text_of(mail)

      expect(mail.to).to eq([ nameless.email_address ])
      expect(mail.subject).to eq("alpha has ended")
      expect(text).to include("Scheduled end reached at 2026-11-25T12:00:00Z")
      expect(text).to include("turn 42")
      expect(text).to include("Your country, Sylvania, finished 2nd.")
      expect(text).to match(/^1\s+Freedonia\s+Ada\s+31\s+12,345\s+678\s+31,250\s+12\.4\s+3\.5\s+8\.3\s+4\.0\s+5\s+2\s+3\s+1\s*$/)
      expect(text).to match(/^2\s+Sylvania\s+9\s+2,100\s+40\s+900\s+1\.0\s+0\.0\s+0\.0\s+0\.0\s+0\s+0\s+0\s+0\s*$/)
      expect(text).to match(game_link)
    end

    it "sends an HTML table with the same stats" do
      html = html_of(GameMailer.with(country: freedonia).game_finished)

      expect(html).to include("<table")
      expect(html).to include("Freedonia").and include("Ada").and include("12,345").and include("Nukes")
      expect(html).to include("Your country, <strong>Freedonia</strong>, finished 1st.")
      expect(html).to match(/href="#{game_link.source}"/)
    end

    it "shows no email address" do
      mail = GameMailer.with(country: freedonia).game_finished

      [ text_of(mail), html_of(mail) ].each do |body|
        expect(body).not_to include(ada.email_address)
        expect(body).not_to include(nameless.email_address)
      end
    end

    context "when no standings were recorded" do
      let(:standings) { nil }

      it "says the final stats could not be read and still links the game" do
        mail = GameMailer.with(country: freedonia).game_finished

        expect(text_of(mail)).to include("The final stats could not be read.")
        expect(text_of(mail)).to match(game_link)
        expect(text_of(mail)).not_to include("finished 1st")
        expect(html_of(mail)).not_to include("<table")
      end
    end

    context "when the standings carry only sector counts" do
      let(:standings) { [ { number: 1, name: "Freedonia", sectors: 31 }, { number: 2, name: "Sylvania", sectors: 9 } ] }

      it "shows a dash for each missing stat" do
        text = text_of(GameMailer.with(country: freedonia).game_finished)

        expect(text).to match(/^1\s+Freedonia\s+Ada\s+31(\s+–){11}\s*$/)
      end
    end
  end
end
