require "rails_helper"

# R-125
RSpec.describe WeeklyAdminSummaryJob, type: :job do
  include ActiveSupport::Testing::TimeHelpers

  it "sends the summary to every admin and to no one else, all for the same week" do
    first, second = FactoryBot.create_list(:user, 2, :admin)
    FactoryBot.create(:user)
    now = Time.utc(2026, 11, 2, 13, 0, 0)

    expect { travel_to(now) { described_class.perform_now } }
      .to have_enqueued_mail(AdminMailer, :weekly_summary).exactly(2).times
      .and have_enqueued_mail(AdminMailer, :weekly_summary).with(params: { admin: first, to: now }, args: [])
      .and have_enqueued_mail(AdminMailer, :weekly_summary).with(params: { admin: second, to: now }, args: [])
  end
end
