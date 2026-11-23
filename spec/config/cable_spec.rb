require "rails_helper"

# Guards the production half of config/cable.yml, which the test environment
# doesn't load (it uses the test adapter). Solid Cable deletes expired
# messages from a scheduled job (config/recurring.yml), not after every
# broadcast.
RSpec.describe "Action Cable message trimming in production" do
  # Without `connects_to`, which would point Solid Cable's model at a database
  # the test environment doesn't name; the test database is the same primary.
  let(:production) do
    ActiveSupport::OrderedOptions.new.update(
      YAML.load_file(Rails.root.join("config/cable.yml")).fetch("production").except("connects_to").symbolize_keys
    )
  end

  before { allow(SolidCable).to receive(:cable_config).and_return(production) }

  it "doesn't run the trim job on every broadcast" do
    expect(SolidCable.autotrim?).to be(false)
  end

  it "deletes every expired message in one scheduled run, and keeps the rest" do
    3.times { |i| SolidCable::Message.broadcast("old-#{i}", "{}") }
    SolidCable::Message.update_all(created_at: (SolidCable.message_retention + 1.minute).ago)
    SolidCable::Message.broadcast("recent", "{}")

    SolidCable::TrimJob.perform_now

    expect(SolidCable::Message.pluck(:channel)).to eq([ "recent" ])
  end
end
