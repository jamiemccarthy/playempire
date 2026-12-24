require "rails_helper"

# The new-game form's sliders, the world size it recommends, the text saying
# what a world would be like, and the choices the browser won't submit
# (app/javascript/controllers/world_land_controller.js).
RSpec.describe "Choosing a new game's land", type: :system do
  def choose(width: nil, height: nil, countries: nil, sectors: nil)
    # Countries first, since changing them sets the size.
    { "Number of countries" => countries, "World width" => width, "World height" => height,
      "Sectors per country" => sectors }.each do |label, value|
      fill_in label, with: value if value
    end
  end

  # Moves a slider as a drag does: one input event per value passed through.
  def slide(label, *values)
    slider = find("input[type=range][aria-label='#{label} slider']")
    values.each do |value|
      slider.execute_script("this.value = arguments[0]; this.dispatchEvent(new Event('input', { bubbles: true }))", value)
    end
  end

  def world_size
    [ "World width", "World height" ].map { |label| find_field(label).value.to_i }
  end

  def slider_value(label)
    find("input[type=range][aria-label='#{label} slider']").value.to_i
  end

  def valid?(label)
    find_field(label).evaluate_script("this.checkValidity()")
  end

  let(:advice) { find("#game_land_advice", visible: :all) }

  describe "on the player's form" do
    before do
      sign_in_as(FactoryBot.create(:user))
      visit new_game_path
    end

    # R-153
    it "loads with the world recommended for the default countries, and describes it" do
      expect(find_field("Number of countries").value).to eq("6")
      expect(find_field("Sectors per country").value).to eq("34")
      expect(world_size).to eq([ 72, 36 ])
      # Exact, so it has no "Recommended size": the defaults are the recommendation.
      expect(advice).to have_text("Land covers about 16% of the world. Each country's home island has 30 sectors, " \
                                  "with 3 mountains. Each also has 2 small islands of about 2 sectors nearby. " \
                                  "Room for a full economy. Open seas: about 6 sectors of sea between neighbors, too wide to bridge and out of " \
                                  "fortress range, so reaching a rival takes ships.", exact: true)
      expect([ "Number of countries", "World width", "World height", "Sectors per country" ].map { |label| slider_value(label) })
        .to eq([ 6, 72, 36, 34 ])
      expect(valid?("Sectors per country")).to be(true)
    end

    # R-153
    it "resizes the world as the countries slider moves, up and down, always to a world a player can create" do
      sizes = (1..20).map do |countries|
        slide("Number of countries", countries)
        expect(find_field("Number of countries").value).to eq(countries.to_s)
        width, height = world_size
        expect([ slider_value("World width"), slider_value("World height") ]).to eq([ width, height ])
        expect(valid?("World width") && valid?("World height") && valid?("Sectors per country")).to be(true),
               "#{width}x#{height} for #{countries} countries is refused"
        expect(advice).to have_text("Open seas") if countries > 1
        expect(advice).to have_no_text("Recommended size")
        width * height
      end
      expect(sizes).to eq(sizes.sort)
      expect(sizes.uniq.size).to be > 15

      slide("Number of countries", 12, 8, 4)
      expect(world_size).to eq([ 60, 30 ])
    end

    # R-153
    it "keeps a size chosen after the countries, and says what was recommended, until the countries change" do
      slide("Number of countries", 10)
      slide("World width", 80, 64)
      slide("World height", 40, 32)

      expect(world_size).to eq([ 64, 32 ])
      expect(find_field("Number of countries").value).to eq("10")
      expect(advice).to have_text("Hardly any sea: about 2 sectors of sea between neighbors, close enough to bridge and " \
                                  "within fortress range from the start")
      expect(advice).to have_text("Recommended size for these countries: 96×48.")

      choose(sectors: 25)
      expect(world_size).to eq([ 64, 32 ])

      slide("Number of countries", 6)
      expect(world_size).not_to eq([ 64, 32 ])
    end

    # R-153
    it "changes the land with its own slider, leaving the world's size, and takes a typed number past the slider's end" do
      slide("Sectors per country", 60, 100)
      expect(find_field("Sectors per country").value).to eq("100")
      expect(world_size).to eq([ 72, 36 ])
      expect(advice).to have_text("Large countries")
      expect(advice).to have_text("Recommended size for these countries:")

      slide("Number of countries", 5)
      expect(find_field("Sectors per country").value).to eq("100")

      choose(countries: 2, width: 128, height: 128, sectors: 600)
      expect(slider_value("Sectors per country")).to eq(200)
      expect(valid?("Sectors per country")).to be(true)
    end

    # R-153
    it "recommends a bigger world for more land each, and moves the slider when a number is typed" do
      choose(sectors: 100)
      choose(countries: 8)
      expect(world_size).to eq([ 116, 58 ])
      expect(slider_value("Number of countries")).to eq(8)
      choose(countries: 20)
      expect(world_size).to eq([ 128, 128 ])
      choose(width: 100)
      expect(slider_value("World width")).to eq(100)
    end

    # R-152
    it "says when countries are cramped, small or large" do
      choose(width: 128, height: 128, countries: 4, sectors: 25)
      expect(advice).to have_text("Cramped: a home island hasn't room for one of each kind of sector")
      choose(sectors: 26)
      expect(advice).to have_text("Small countries")
      choose(sectors: 32)
      expect(advice).to have_text("Room for a full economy")
      choose(sectors: 81)
      expect(advice).to have_text("Large countries")
    end

    # R-152
    it "says how much sea the same land leaves in worlds of different sizes" do
      choose(width: 64, height: 32, countries: 6, sectors: 34)
      expect(advice).to have_text("Narrow seas: about 5 sectors of sea between neighbors, too wide to bridge, but fortresses can fire")
      choose(height: 64)
      expect(advice).to have_text("Open seas: about 10 sectors of sea")
      choose(width: 128)
      expect(advice).to have_text("Wide oceans: about 17 sectors of sea")
      choose(countries: 1)
      expect(advice).to have_no_text("sectors of sea")
    end

    # R-152
    it "agrees with the server on the most land that fits, and won't submit more" do
      [ [ 64, 32, 10 ], [ 32, 64, 10 ], [ 48, 64, 7 ], [ 128, 128, 20 ], [ 90, 50, 13 ] ].each do |width, height, countries|
        islands, island_size = countries.odd? ? [ 6, 1 ] : [ 3, 5 ]
        largest = WorldLand.new(world_x: width, world_y: height, num_countries: countries,
                                islands: islands, island_size: island_size).largest_per_country

        choose(width: width, height: height, countries: countries, sectors: largest)
        slide("Small islands per country", islands)
        slide("Sectors per small island", island_size)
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

    # R-178
    it "says what mountains, coasts and small islands do to the land, without changing the world's size" do
      slide("Mountains (% of each home island)", 30)
      expect(advice).to have_text("home island has 30 sectors, with 9 mountains.")
      expect(advice).to have_text("Small countries")
      slide("Mountains (% of each home island)", 0)
      expect(advice).to have_text("with no mountains.")

      slide("Small islands per country", 1)
      slide("Sectors per small island", 10)
      expect(advice).to have_text("home island has 24 sectors, with no mountains. Each also has 1 small island of about 10 sectors")
      slide("Small islands per country", 0)
      expect(advice).to have_text("home island has 34 sectors")
      expect(advice).to have_no_text("small island")
      expect(world_size).to eq([ 72, 36 ])

      # Two rivals with long coasts come closer than two with short ones.
      choose(width: 128, height: 128, countries: 2, sectors: 600)
      slide("Jagged coasts (%)", 0)
      round = advice.text[/about (\d+) sectors of sea/, 1].to_i
      slide("Jagged coasts (%)", 50)
      expect(advice.text[/about (\d+) sectors of sea/, 1].to_i).to be < round
    end

    # R-178
    it "won't submit small islands that leave no room for a home island" do
      choose(sectors: 40)
      slide("Small islands per country", 5)
      slide("Sectors per small island", 7)
      expect(advice).to have_text("Too little land: the small islands take 35 of each country's sectors")
      expect(advice).to have_text("Choose at least 41 sectors per country")
      expect(valid?("Sectors per country")).to be(false)
      choose(sectors: 41)
      expect(valid?("Sectors per country")).to be(true)
    end

    # R-152
    it "says a world is too small when even the fewest sectors don't fit" do
      choose(width: 16, height: 16, countries: 20, sectors: 10)
      expect(advice).to have_text("This world is too small for that many countries")
    end

    # R-152
    it "marks the height invalid when one side is more than twice the other" do
      choose(width: 64, height: 32, countries: 4)
      expect(valid?("World height")).to be(true)
      choose(width: 66)
      expect(valid?("World height")).to be(false)
      expect(advice).to have_text("Neither side of the world can be more than 2 times the other.")
      choose(width: 32, height: 64)
      expect(valid?("World height")).to be(true)
    end

    # R-152
    it "creates a game with the sectors chosen" do
      fill_in "Name", with: "big-islands"
      choose(width: 64, height: 64, countries: 4, sectors: 60)
      slide("Mountains (% of each home island)", 20)
      slide("Jagged coasts (%)", 35)
      slide("Small islands per country", 3)
      slide("Sectors per small island", 4)
      click_button "Create game"

      expect(page).to have_text("Your game is being set up")
      expect(page).to have_text("60 sectors per country: a 48-sector home island with 9 mountains, and 3 small islands of about 4 sectors")
      expect(Game.find_by!(name: "big-islands").settings)
        .to include("sectors_per_country" => 60, "mountain_percent" => 20, "coast_percent" => 35,
                    "islands_per_country" => 3, "island_size" => 4)
    end
  end

  # R-153
  it "keeps the submitted size when the server refuses the form" do
    player = FactoryBot.create(:user)
    sign_in_as(player)
    visit new_game_path
    fill_in "Name", with: "admin"
    choose(countries: 4, width: 64, height: 64)
    click_button "Create game"

    expect(page).to have_text("is reserved")
    expect(world_size).to eq([ 64, 64 ])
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

  # R-19
  it "marks an odd world size invalid on the admin's form" do
    sign_in_as(FactoryBot.create(:user, :admin))
    visit new_admin_game_path

    choose(width: 101, height: 64)
    expect(valid?("World width")).to be(false)
    expect(valid?("World height")).to be(true)
    choose(width: 102, height: 63)
    expect(valid?("World width")).to be(true)
    expect(valid?("World height")).to be(false)
  end
end
