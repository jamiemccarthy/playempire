require "rails_helper"

# Guards config/queue.yml. The test environment runs no workers, so nothing else
# would notice a job on a queue that no worker takes, which waits forever.
# R-180
RSpec.describe "Job queues in production" do
  let(:workers) do
    config = ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/queue.yml")).fetch("production")
    config.fetch("workers").map { |worker| [ Array(worker["queues"]), worker["threads"] * worker["processes"] ] }
  end

  it "has a worker for every queue a job uses" do
    Rails.application.eager_load!
    # A mail's queue depends on which mailer it is from. Rails' own jobs have no
    # queue name until one is configured, and go to the default queue.
    names = ActiveJob::Base.descendants.select(&:name).flat_map do |job|
      next ApplicationMailer.descendants.map(&:deliver_later_queue_name) if job <= ActionMailer::MailDeliveryJob
      next job.queue_name if job.queue_name.is_a?(String)

      # The queue is set by a block, which only runs on an instance. A gem's job
      # can require arguments we don't know, and is skipped.
      instance = begin
        job.new
      rescue ArgumentError
        next []
      end
      instance.queue_name
    end
    used = names.map { |name| name || "default" }.uniq

    expect(used).to include("default", "animations")
    expect(workers.flat_map(&:first)).to match_array(used | [ "solid_queue_recurring" ])
  end

  it "draws animations one at a time, on a worker that does nothing else" do
    queue = SliceRenderJob.queue_name

    expect(workers.select { |queues, _| queues.include?(queue) }).to eq([ [ [ queue ], 1 ] ])
  end
end
