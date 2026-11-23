module Health
  # GET /up/jobs: 200 "ok", or 503 "unhealthy". Watched by the uptime monitor. Anyone can request it, so the
  # response says only whether the queue is healthy; which JobQueueHealth checks failed goes to the log, one line
  # each, prefixed "/up/jobs:".
  # Separate from /up, which is Kamal's deploy health check and must not fail because of the queue. Built on
  # ActionController::Base, as Rails::HealthController is, so no session, sign-in or browser check runs.
  class JobsController < ActionController::Base
    # Ahoy adds these to every controller; an uptime monitor's polls are not visits.
    skip_before_action :track_ahoy_visit
    skip_around_action :set_ahoy_request_store

    rescue_from StandardError do |error|
      Rails.logger.error("/up/jobs: check raised #{error.class}: #{error.message}")
      render plain: "unhealthy", status: :service_unavailable
    end

    def show
      problems = JobQueueHealth.problems
      if problems.empty?
        render plain: "ok"
      else
        problems.each { |problem| Rails.logger.error("/up/jobs: #{problem}") }
        render plain: "unhealthy", status: :service_unavailable
      end
    end
  end
end
