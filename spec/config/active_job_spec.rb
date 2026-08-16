require "rails_helper"

RSpec.describe "Active Job configuration" do
  # Guards config/initializers/active_job.rb. Asserting on ActiveJob::Base rather
  # than ApplicationJob is deliberate: setting it only on ApplicationJob leaves
  # ActionMailer's delivery job enqueueing mid-transaction, and this catches that.
  it "defers job enqueues until after the transaction commits" do
    expect(ActiveJob::Base.enqueue_after_transaction_commit).to be true
  end
end
