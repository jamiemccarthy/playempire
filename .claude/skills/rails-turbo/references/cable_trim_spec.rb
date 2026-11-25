require "rails_helper"

# Copy to spec/config/cable_spec.rb. Checks the production half of
# config/cable.yml, which the test environment never loads (it uses the test
# adapter): Solid Cable deletes expired messages from a scheduled task in
# config/recurring.yml, not after every broadcast. The rails-turbo skill's
# references/cable-monitoring.md § "Trimming on a schedule" says why.
RSpec.describe "Action Cable message trimming in production" do
  # Without `connects_to`, which names a database the test environment doesn't
  # have. Solid Cable's table is in the primary database in every environment.
  let(:production_cable_config) do
    production = Rails.application.config_for(:cable, env: "production")
    ActiveSupport::OrderedOptions.new.update(production.except(:connects_to))
  end

  before { allow(SolidCable).to receive(:cable_config).and_return(production_cable_config) }

  it "doesn't run the trim job after every broadcast" do
    expect(SolidCable.autotrim?).to be(false)
  end

  it "runs the trim job from config/recurring.yml instead" do
    tasks = Rails.application.config_for(:recurring, env: "production")

    expect(tasks.values.map { |task| task[:class] }).to include("SolidCable::TrimJob")
  end

  it "deletes every expired message in one run, and keeps the rest" do
    3.times { |i| SolidCable::Message.broadcast("old-#{i}", "{}") }
    SolidCable::Message.update_all(created_at: (SolidCable.message_retention + 1.minute).ago)
    SolidCable::Message.broadcast("recent", "{}")

    SolidCable::TrimJob.perform_now

    expect(SolidCable::Message.pluck(:channel)).to eq([ "recent" ])
  end
end
