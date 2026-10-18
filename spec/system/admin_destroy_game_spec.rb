require "rails_helper"

# The server refuses a wrong name as well (see the request spec); this checks
# that the button waits for the typed name in a real browser.
RSpec.describe "Destroying a game from its admin page", type: :system do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let!(:game) { FactoryBot.create(:game, name: "alpha", container_name: nil) }

  before do
    allow(ContainerManager).to receive(:new).and_return(instance_double(ContainerManager, availability: :service_unreachable))
  end

  it "keeps the destroy button disabled until the game's name is typed" do
    sign_in_as(admin)
    visit admin_game_path(game)

    expect(page).to have_button("Destroy alpha", disabled: true)

    fill_in "Type alpha to confirm", with: "alph"
    expect(page).to have_button("Destroy alpha", disabled: true)

    fill_in "Type alpha to confirm", with: "alpha"
    click_button "Destroy alpha"

    expect(page).to have_text("alpha destroyed.")
    expect(Game.exists?(game.id)).to be false
  end
end
