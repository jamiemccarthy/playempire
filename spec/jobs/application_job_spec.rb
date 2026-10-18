require "rails_helper"

RSpec.describe ApplicationJob, type: :job do
  include ActiveJob::TestHelper

  it "drops a job whose record was destroyed after it was queued" do
    game = FactoryBot.create(:game, starts_at: 1.day.from_now)
    GameReminderJob.perform_later(game)
    game.destroy!

    expect { perform_enqueued_jobs }.not_to raise_error
    expect(enqueued_jobs).to be_empty
  end
end
