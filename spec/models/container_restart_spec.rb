require "rails_helper"

# R-124
RSpec.describe ContainerRestart, type: :model do
  include ActiveSupport::Testing::TimeHelpers

  let!(:game) { FactoryBot.create(:game, container_name: "empire-game-1") }

  def listing(count, name: "empire-game-1") = [ { name: name, restart_count: count } ]

  it "records nothing for a container Docker has never restarted" do
    ContainerRestart.record(listing(0))

    expect(game.container_restarts).to be_empty
  end

  it "records only the restarts that are new since the last look" do
    ContainerRestart.record(listing(2))
    ContainerRestart.record(listing(2))
    ContainerRestart.record(listing(5))

    expect(game.container_restarts.order(:id).pluck(:restart_count, :restarts)).to eq([ [ 2, 2 ], [ 5, 3 ] ])
  end

  it "starts over when Docker's count goes down, after the container was started by request" do
    ContainerRestart.record(listing(4))
    ContainerRestart.record(listing(0))
    ContainerRestart.record(listing(1))

    expect(game.container_restarts.order(:id).pluck(:restart_count, :restarts)).to eq([ [ 4, 4 ], [ 0, 0 ], [ 1, 1 ] ])
  end

  it "ignores a container that belongs to no game" do
    expect { ContainerRestart.record(listing(3, name: "empire-game-404")) }.not_to change(ContainerRestart, :count)
  end

  it "counts each game's new restarts in a period, leaving out games with none" do
    quiet = FactoryBot.create(:game, container_name: "empire-game-2")
    travel_to(10.days.ago) { ContainerRestart.record(listing(3)) }
    travel_to(2.days.ago) { ContainerRestart.record(listing(5) + listing(0, name: "empire-game-2")) }
    ContainerRestart.record(listing(6))

    expect(ContainerRestart.counts_between(1.week.ago, 1.minute.from_now)).to eq({ game => 3 })
    expect(ContainerRestart.counts_between(1.week.ago, 1.minute.from_now)).not_to have_key(quiet)
  end
end
