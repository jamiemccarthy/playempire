require "rails_helper"

RSpec.describe "GET /up/jobs", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  around { |example| travel_to(Time.zone.parse("2026-11-22 12:00:00 UTC")) { example.run } }

  def heartbeating(kind, at: Time.current)
    SolidQueue::Process.create!(kind: kind, last_heartbeat_at: at, pid: 1, hostname: "web",
                                name: "#{kind.downcase}-#{SecureRandom.hex(4)}")
  end

  # A job due now lands straight in solid_queue_ready_executions; its row is then backdated to `ready_since`.
  # Rails raises on a nested travel_to block, so backdate the row rather than travelling.
  def ready_job(class_name: "SomeJob", ready_since: Time.current)
    job = SolidQueue::Job.create!(queue_name: "default", class_name: class_name, arguments: {}, scheduled_at: Time.current)
    job.ready_execution.update_column(:created_at, ready_since)
    job
  end

  def claimed_job(class_name:, claimed_since:, process:)
    job = ready_job(class_name: class_name)
    job.ready_execution.destroy!
    SolidQueue::ClaimedExecution.create!(job: job, process: process, created_at: claimed_since)
    job
  end

  let!(:worker) { heartbeating("Worker") }
  let(:logged_errors) { [] }

  before do
    heartbeating("Dispatcher")
    heartbeating("Scheduler")
    allow(Rails.logger).to receive(:error) { |message| logged_errors << message }
  end

  # The response says only "unhealthy", since anyone can request it; the failed checks go to the log.
  def expect_unhealthy(*problems)
    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).to eq("unhealthy")
    expect(logged_errors).to eq(problems.map { |problem| "/up/jobs: #{problem}" })
  end

  it "answers ok when every queue process is heartbeating and nothing is waiting or overdue" do
    ready_job(ready_since: 29.minutes.ago)
    claimed_job(class_name: "SomeJob", claimed_since: 59.minutes.ago, process: worker)

    get "/up/jobs"

    expect(response).to have_http_status(:ok)
    expect(response.body).to eq("ok")
  end

  it "fails when the worker has stopped heartbeating" do
    worker.update_column(:last_heartbeat_at, 6.minutes.ago)

    get "/up/jobs"

    expect_unhealthy("Worker: no heartbeat in the last 5 minutes")
  end

  # R-180
  it "doesn't take the worker that only draws animations for the one that runs everything else" do
    heartbeating("Worker").update!(metadata: { queues: "animations" })
    worker.destroy!

    get "/up/jobs"

    expect_unhealthy("Worker: no heartbeat in the last 5 minutes")
  end

  it "fails when the dispatcher or scheduler is missing" do
    SolidQueue::Process.where(kind: %w[Dispatcher Scheduler]).delete_all

    get "/up/jobs"

    expect_unhealthy("Dispatcher: no heartbeat in the last 5 minutes",
                     "Scheduler: no heartbeat in the last 5 minutes")
  end

  it "fails when a job due now has waited more than 30 minutes to start" do
    ready_job(ready_since: 31.minutes.ago)

    get "/up/jobs"

    expect_unhealthy("Queue stalled: a job in default has waited 31 minutes to start")
  end

  it "ignores a job scheduled for later" do
    SolidQueue::Job.create!(queue_name: "default", class_name: "SomeJob", arguments: {},
                            scheduled_at: 2.hours.from_now)

    get "/up/jobs"

    expect(response).to have_http_status(:ok)
  end

  it "fails when a job has run longer than the default hour" do
    claimed_job(class_name: "SomeJob", claimed_since: 61.minutes.ago, process: worker)

    get "/up/jobs"

    expect_unhealthy("SomeJob: running for 61 minutes, limit 60")
  end

  it "uses a job class's own max_runtime" do
    stub_const("LongReportJob", Class.new(ApplicationJob) { self.max_runtime = 12.hours })

    claimed_job(class_name: "LongReportJob", claimed_since: 11.hours.ago, process: worker)
    get "/up/jobs"
    expect(response).to have_http_status(:ok)

    SolidQueue::ClaimedExecution.update_all(created_at: 12.hours.ago - 1.minute)
    get "/up/jobs"
    expect_unhealthy("LongReportJob: running for 721 minutes, limit 720")
  end

  it "uses the default limit for a job class that no longer exists" do
    claimed_job(class_name: "RemovedLongAgoJob", claimed_since: 61.minutes.ago, process: worker)

    get "/up/jobs"

    expect_unhealthy("RemovedLongAgoJob: running for 61 minutes, limit 60")
  end

  it "answers a bare 503 when a check raises, and logs the error" do
    allow(JobQueueHealth).to receive(:problems).and_raise(ActiveRecord::ConnectionNotEstablished, "secret host")

    get "/up/jobs"

    expect(response).to have_http_status(:service_unavailable)
    expect(response.body).to eq("unhealthy")
    expect(logged_errors).to eq([ "/up/jobs: check raised ActiveRecord::ConnectionNotEstablished: secret host" ])
  end

  # A browser user agent, since Ahoy already ignores the test client's as a bot's.
  it "needs no sign-in and records no visit" do
    browser = "Mozilla/5.0 (Macintosh; Intel Mac OS X 14_5) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Safari/605.1.15"
    expect { get "/up/jobs", headers: { "HTTP_USER_AGENT" => browser } }.not_to change(Ahoy::Visit, :count)
    expect(response).to have_http_status(:ok)
  end
end
