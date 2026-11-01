require "rails_helper"

RSpec.describe "Manual", type: :system do
  def listed?(name)
    page.has_css?(".pe-manual__entry-name", text: /\A#{name}\z/, wait: 0)
  end

  # R-119
  it "leaves out Expert pages and the Server chapter until Expert is ticked, and keeps the choice" do
    visit manual_path

    expect(page).to have_unchecked_field("Expert")
    expect(page).to have_css(".pe-manual__entry-name", text: /\Amove\z/)
    expect(listed?("Kill")).to be(false)
    expect(page).to have_no_css("h2", text: "Servers")
    expect(page).to have_css("h2", text: "Subjects")
    expect(page).to have_link("Syntax")

    check "Expert"
    expect(page).to have_css(".pe-manual__entry-name", text: /\AKill\z/)
    expect(page).to have_css("h2", text: "Servers")

    visit manual_path
    expect(page).to have_checked_field("Expert")
    expect(page).to have_css(".pe-manual__entry-name", text: /\AKill\z/)

    uncheck "Expert"
    expect(page).to have_no_css(".pe-manual__entry-name", text: /\AKill\z/)
  end

  # R-119
  it "offers to show Expert pages when a search matches only those, and hides the offer once they show" do
    visit manual_path(q: "technology")

    expect(page).to have_css(".pe-manual__expert-matches", text: "1 Expert page matches.")
    expect(listed?("Technology")).to be(false)

    click_button "Show Expert pages"
    expect(page).to have_css(".pe-manual__entry-name", text: /\ATechnology\z/)
    expect(page).to have_checked_field("Expert")
    expect(page).to have_no_css(".pe-manual__expert-matches")
  end
end
