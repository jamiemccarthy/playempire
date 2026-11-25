require "rails_helper"

# Copy to spec/config/scheduled_job_logging_spec.rb. Checks
# config/initializers/scheduled_job_logging.rb.
RSpec.describe "Logging of scheduled jobs" do
  context "with a job on the list" do
    let(:logged) { Hash.new { |hash, level| hash[level] = [] } }

    before do
      stub_const("FrequentJob", Class.new(ApplicationJob) { def perform; end })
      stub_const("FrequentFailingJob", Class.new(ApplicationJob) { def perform = raise("boom") })
      stub_const("OtherJob", Class.new(ApplicationJob) { def perform; end })
      stub_const("ScheduledJobLogging::JOBS_LOGGED_AT_DEBUG", %w[FrequentJob FrequentFailingJob])

      %i[debug info error].each do |level|
        allow(ActiveJob::Base.logger).to receive(level).and_wrap_original do |original, *args, **kwargs, &block|
          logged[level] << (kwargs[:message] || args.first).to_s
          original.call(*args, **kwargs, &block)
        end
      end
    end

    def lines_naming(level, job_name) = logged[level].grep(/\b#{Regexp.escape(job_name)}\b/)

    it "logs its enqueue, start and finish at debug" do
      FrequentJob.perform_later
      FrequentJob.perform_now

      expect(lines_naming(:debug, "FrequentJob")).to contain_exactly(
        a_string_starting_with("Enqueued FrequentJob"),
        a_string_starting_with("Performing FrequentJob"),
        a_string_starting_with("Performed FrequentJob")
      )
      expect(lines_naming(:info, "FrequentJob")).to be_empty
    end

    it "still logs its failure as an error" do
      expect { FrequentFailingJob.perform_now }.to raise_error(RuntimeError, "boom")

      expect(lines_naming(:error, "FrequentFailingJob")).to contain_exactly(a_string_starting_with("Error performing FrequentFailingJob"))
    end

    it "leaves other jobs at info" do
      OtherJob.perform_now

      expect(lines_naming(:info, "OtherJob")).to contain_exactly(
        a_string_starting_with("Performing OtherJob"),
        a_string_starting_with("Performed OtherJob")
      )
    end
  end

  it "lists every task config/recurring.yml runs at least hourly" do
    tasks = Rails.application.config_for(:recurring, env: "production").map do |key, options|
      SolidQueue::RecurringTask.from_configuration(key.to_s, **options)
    end
    frequent = tasks.select do |task|
      first = task.next_time_after(Time.utc(2026, 1, 1))
      task.next_time_after(first) - first <= 1.hour
    end
    job_names = frequent.map { |task| task.class_name || "SolidQueue::RecurringJob" }.uniq

    expect(ScheduledJobLogging::JOBS_LOGGED_AT_DEBUG).to include(*job_names)
  end
end
