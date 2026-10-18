require "rails_helper"

# The admin dashboard: the one screen an admin lands on, linking the
# admin areas and showing what needs attention — the pending moderation queue
# count and the forum categories (so a just-created category is visible here).
RSpec.describe "Admin dashboard", type: :request do
  let(:admin) { FactoryBot.create(:user, :admin) }
  let(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:reporter) { FactoryBot.create(:country, game: game).user }

  # The dashboard checks Docker and the gateway (AdminAnomalies); both are up here.
  before do
    allow(ContainerManager).to receive(:new).and_return(instance_double(ContainerManager, availability: :available, list: []))
    allow(EmpireGateway).to receive(:up?).and_return(true)
  end

  def sign_in_as(user)
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  it "links the admin areas, lists forum categories, and shows the pending moderation count" do
    ForumCategory.create!(name: "Strategy")
    running = FactoryBot.create(:game, name: "beta", status: "running", container_name: "playempire-game-9")
    sender = FactoryBot.create(:country, game: game)
    Message.create!(game: game, sender: sender, kind: :direct, body: "offensive text")
    Report.capture(recordable: Message.last, reporter: reporter)

    sign_in_as(admin)
    get admin_root_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Forum categories")
    expect(response.body).to include("/admin/categories")
    expect(response.body).to include("Strategy")
    expect(response.body).to include("Moderation (1)")
    # A featured running game links to its admin page, and the games list is
    # reachable from a nav link above the game sections.
    expect(response.body).to include("href=\"/admin/games/beta\"")
    expect(response.body).to include(">All games</a>")
  end
end
