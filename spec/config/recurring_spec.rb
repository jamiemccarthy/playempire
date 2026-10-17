require "rails_helper"

# Guards config/recurring.yml, which only production loads, so nothing else in
# the suite would notice a task that is missing or doesn't parse.
RSpec.describe "Recurring job schedule" do
  def production_tasks
    config = YAML.load_file(Rails.root.join("config/recurring.yml")).fetch("production")
    config.to_h do |key, options|
      [ key, SolidQueue::RecurringTask.from_configuration(key, **options.symbolize_keys) ]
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
  it "evaluates game endings once per update at the default update pace" do
    task = task_for(GameEvaluationJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to eq(GameOptions::DEFAULTS[:update_minutes])
  end

  # R-33
  it "runs the container reconciler" do
    task = task_for(GameReconciliationJob)

    expect(task).not_to be_nil
    expect(interval_minutes(task)).to be <= 60
  end
end
