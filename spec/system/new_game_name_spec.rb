require "rails_helper"

# The message under the new-game form's name (app/javascript/controllers/game_name_controller.js).
RSpec.describe "Typing a new game's name", type: :system do
  let(:message) { find("#game_name_message", visible: :all) }

  def name_valid?
    find_field("Name").evaluate_script("this.checkValidity()")
  end

  before { sign_in_as(FactoryBot.create(:user, :admin)) }

  # R-154
  it "says what is wrong with the name while it is typed, and won't submit it" do
    FactoryBot.create(:game, name: "taken")
    visit new_game_path
    expect(message).to have_text("", exact: true)

    fill_in "Name", with: "Winter War"
    expect(message).to have_text("Name can only have lowercase letters, digits and hyphens")
    expect(name_valid?).to be(false)

    fill_in "Name", with: "admin"
    expect(message).to have_text("Name is reserved. Choose a different one.", exact: true)
    expect(name_valid?).to be(false)
    click_button "Create game"
    expect(page).to have_current_path(new_game_path)

    fill_in "Name", with: "taken"
    expect(message).to have_text("Name has already been taken.", exact: true)

    fill_in "Name", with: "winter-war"
    expect(message).to have_text("This name is available.", exact: true)
    expect(name_valid?).to be(true)
  end

  # R-154
  it "calls a name too short only once the field is left" do
    visit new_game_path
    fill_in "Name", with: "abc"
    # Longer than the pause it waits for before asking.
    sleep 0.6
    expect(message).to have_text("", exact: true)

    find_field("World width").click
    expect(message).to have_text("Name is too short (minimum is 4 characters).", exact: true)
  end

  # R-154
  it "keeps the space for the message, so the form doesn't move when it appears" do
    visit new_admin_game_path
    top = -> { find_field("Number of countries").evaluate_script("this.getBoundingClientRect().top + window.scrollY") }
    before = top.call

    # The longest message.
    fill_in "Name", with: "Winter War"
    expect(message).to have_text("must start with a letter or digit.")
    expect(top.call).to eq(before)
  end
end
