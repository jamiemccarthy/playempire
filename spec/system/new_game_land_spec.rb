require "rails_helper"

# The text under the new-game form's sectors-per-country field, and the
# choices the browser won't submit (app/javascript/controllers/world_land_controller.js).
RSpec.describe "Choosing a new game's land", type: :system do
  def choose(width: nil, height: nil, countries: nil, sectors: nil)
    { "World width" => width, "World height" => height,
      "Number of countries" => countries, "Sectors per country" => sectors }.each do |label, value|
      fill_in label, with: value if value
    end
  end

  def valid?(label)
    find_field(label).evaluate_script("this.checkValidity()")
  end

  let(:advice) { find("#game_land_advice", visible: :all) }

  # R-152
  describe "on the player's form" do
    before do
      sign_in_as(FactoryBot.create(:user))
      visit new_game_path
    end

    it "describes the defaults when the page loads" do
      expect(find_field("Sectors per country").value).to eq("34")
      expect(advice).to have_text("Land covers about 33% of the world. Room for a full economy. Hardly any sea: " \
                                  "about 2 sectors of sea between neighbors, close enough to bridge")
      expect(valid?("Sectors per country")).to be(true)
    end

    it "says when countries are cramped, small or large" do
      choose(width: 128, height: 128, countries: 4, sectors: 19)
      expect(advice).to have_text("Cramped: a country hasn't room for one of each kind of sector")
      choose(sectors: 20)
      expect(advice).to have_text("Small countries")
      choose(sectors: 30)
      expect(advice).to have_text("Room for a full economy")
      choose(sectors: 80)
      expect(advice).to have_text("Large countries")
    end

    it "says how much sea the same land leaves in worlds of different sizes" do
      choose(width: 64, height: 32, countries: 6, sectors: 34)
      expect(advice).to have_text("Narrow seas: about 5 sectors of sea")
      choose(height: 64)
      expect(advice).to have_text("Open seas: about 10 sectors of sea")
      choose(width: 128)
      expect(advice).to have_text("Wide oceans: about 17 sectors of sea")
      choose(countries: 1)
      expect(advice).to have_no_text("sectors of sea")
    end

    it "agrees with the server on the most land that fits, and won't submit more" do
      [ [ 64, 32, 10 ], [ 32, 64, 10 ], [ 48, 64, 7 ], [ 128, 128, 20 ], [ 90, 50, 13 ] ].each do |width, height, countries|
        largest = WorldLand.new(world_x: width, world_y: height, num_countries: countries).largest_per_country

        choose(width: width, height: height, countries: countries, sectors: largest)
        expect(valid?("Sectors per country")).to be(true), "#{largest} refused on #{width}x#{height} for #{countries}"

        choose(sectors: largest + 1)
        expect(advice).to have_text("it has room for at most #{largest} sectors per country")
        expect(valid?("Sectors per country")).to be(false)
      end

      fill_in "Name", with: "too-much-land"
      click_button "Create game"
      expect(page).to have_current_path(new_game_path)
      expect(Game.where(name: "too-much-land")).not_to exist
    end

    it "says a world is too small when even the fewest sectors don't fit" do
      choose(width: 16, height: 16, countries: 20, sectors: 10)
      expect(advice).to have_text("This world is too small for that many countries")
    end

    it "marks the height invalid when one side is more than twice the other" do
      choose(width: 64, height: 32, countries: 4)
      expect(valid?("World height")).to be(true)
      choose(width: 66)
      expect(valid?("World height")).to be(false)
      choose(width: 32, height: 64)
      expect(valid?("World height")).to be(true)
    end

    it "creates a game with the sectors chosen" do
      fill_in "Name", with: "big-islands"
      choose(width: 64, height: 64, countries: 4, sectors: 60)
      click_button "Create game"

      expect(page).to have_text("Your game is being set up")
      expect(page).to have_text("60 sectors per country")
      expect(Game.find_by!(name: "big-islands").sectors_per_country).to eq(60)
    end
  end

  # R-152
  it "warns an admin about land that won't fit without stopping them" do
    sign_in_as(FactoryBot.create(:user, :admin))
    visit new_admin_game_path

    choose(width: 100, height: 32, sectors: 200)
    expect(advice).to have_text("Too much land for this world")
    expect(valid?("Sectors per country")).to be(true)
    expect(valid?("World height")).to be(true)
  end
end
