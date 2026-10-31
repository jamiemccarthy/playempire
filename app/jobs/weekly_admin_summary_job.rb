# Sends each admin the weekly summary (D-73). Every mail covers the same week,
# ending when this job runs.
class WeeklyAdminSummaryJob < ApplicationJob
  queue_as :default

  def perform
    to = Time.current
    User.where(admin: true).find_each do |admin|
      AdminMailer.with(admin: admin, to: to).weekly_summary.deliver_later
    end
  end
end
