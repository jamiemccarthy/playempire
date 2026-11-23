require "rails_helper"

# Guards config/initializers/scheduled_job_logging.rb.
RSpec.describe "Logging of scheduled jobs" do
  let(:logged) { Hash.new { |hash, level| hash[level] = [] } }

  before do
    %i[debug info error].each do |level|
      allow(ActiveJob::Base.logger).to receive(level).and_wrap_original do |original, *args, **kwargs, &block|
        logged[level] << (kwargs[:message] || args.first).to_s
        original.call(*args, **kwargs, &block)
      end
    end
  end

  def lines_naming(level, job_name) = logged[level].grep(/\b#{Regexp.escape(job_name)}\b/)

  it "logs a scheduled job's enqueue, start and finish at debug" do
    GameStatusRefreshJob.perform_later
    GameStatusRefreshJob.perform_now

    expect(lines_naming(:debug, "GameStatusRefreshJob")).to contain_exactly(
      a_string_starting_with("Enqueued GameStatusRefreshJob"),
      a_string_starting_with("Performing GameStatusRefreshJob"),
      a_string_starting_with("Performed GameStatusRefreshJob")
    )
    expect(lines_naming(:info, "GameStatusRefreshJob")).to be_empty
  end

  it "still logs a scheduled job's failure as an error" do
    allow(Game).to receive(:where).and_raise(RuntimeError, "boom")

    expect { GameStatusRefreshJob.perform_now }.to raise_error(RuntimeError, "boom")

    expect(lines_naming(:error, "GameStatusRefreshJob")).to contain_exactly(a_string_starting_with("Error performing GameStatusRefreshJob"))
  end

  it "leaves other jobs at info" do
    stub_const("SomeOtherJob", Class.new(ApplicationJob) { def perform; end })

    SomeOtherJob.perform_now

    expect(lines_naming(:info, "SomeOtherJob")).to contain_exactly(
      a_string_starting_with("Performing SomeOtherJob"),
      a_string_starting_with("Performed SomeOtherJob")
    )
  end

  it "covers every task config/recurring.yml runs at least hourly" do
    config = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    tasks = config.map { |key, options| SolidQueue::RecurringTask.from_configuration(key, **options.symbolize_keys) }
    frequent = tasks.select do |task|
      first = task.next_time_after(Time.utc(2026, 1, 1))
      task.next_time_after(first) - first <= 1.hour
    end
    # A `command:` task runs as SolidQueue::RecurringJob.
    job_names = frequent.map { |task| task.class_name || "SolidQueue::RecurringJob" }.uniq

    expect(ScheduledJobLogging::JOBS_LOGGED_AT_DEBUG).to include(*job_names)
  end
end
