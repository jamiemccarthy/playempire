require "rails_helper"

# Guards config/recurring.yml, which only production loads, so nothing else in
# the suite would notice a task that is missing or doesn't parse.
RSpec.describe "Recurring job schedule" do
  def production_tasks
    config = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    config.to_h do |key, options|
      [ key, SolidQueue::RecurringTask.from_configuration(key, **options.deep_symbolize_keys) ]
    end
  end

  # Minutes between two consecutive runs of a task.
  def interval_minutes(task)
    first = task.next_time_after(Time.utc(2026, 1, 1))
    ((task.next_time_after(first) - first) / 60).round
  end

  def task_for(job_class)
    production_tasks.values.find { |task| task.class_name == job_class.name }
  end

  it "has only tasks Solid Queue accepts" do
    production_tasks.each do |key, task|
      expect(task).to be_valid, "#{key}: #{task.errors.full_messages.to_sentence}"
    end
  end

  # R-72
  it "evaluates game endings every minute, the shortest update interval a game can have" do
    task = task_for(GameEvaluationJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to eq(1)
  end

  # R-137
  it "refreshes games whose update is due every minute, and every running game hourly" do
    due, all = production_tasks.values_at("refresh_game_status", "refresh_all_game_statuses")

    expect([ due, all ].map(&:class_name)).to all(eq("GameStatusRefreshJob"))
    expect(interval_minutes(due)).to eq(1)
    expect(interval_minutes(all)).to eq(60)

    received = []
    allow_any_instance_of(GameStatusRefreshJob).to receive(:perform) { |_job, **options| received << options }
    [ due, all ].each { |task| GameStatusRefreshJob.perform_now(**task.arguments.first.to_h) }
    expect(received).to eq([ {}, { all: true } ])
  end

  # R-33
  it "runs the container reconciler" do
    task = task_for(GameReconciliationJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to be <= 60
  end

  # cable.yml turns off Solid Cable's trimming after each broadcast, so nothing
  # else deletes expired messages (spec/config/cable_spec.rb).
  it "trims expired Action Cable messages at least hourly" do
    task = task_for(SolidCable::TrimJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to be <= 60
  end

  # Sign-up addresses are plain text until the account exists; this is what
  # limits how long an abandoned one stays.
  it "deletes expired sign-up sessions hourly" do
    task = task_for(PurgeExpiredSignupSessionsJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to be <= 60
  end

  # R-125
  it "sends the admin summary once a week" do
    task = task_for(WeeklyAdminSummaryJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to eq(7 * 24 * 60)
  end
end
