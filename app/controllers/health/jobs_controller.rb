module Health
  # GET /up/jobs: 200 "ok", or 503 with one line per failed JobQueueHealth check. Watched by the uptime monitor.
  # Separate from /up, which is Kamal's deploy health check and must not fail because of the queue. Built on
  # ActionController::Base, as Rails::HealthController is, so no session, sign-in or browser check runs.
  class JobsController < ActionController::Base
    # Ahoy adds these to every controller; an uptime monitor's polls are not visits.
    skip_before_action :track_ahoy_visit
    skip_around_action :set_ahoy_request_store

    # The error class only: a database error's message can name the host.
    rescue_from StandardError do |error|
      Rails.logger.error("Health::JobsController: #{error.class}: #{error.message}")
      render plain: "Check failed: #{error.class}", status: :service_unavailable
    end

    def show
      problems = JobQueueHealth.problems
      if problems.empty?
        render plain: "ok"
      else
        render plain: problems.join("\n"), status: :service_unavailable
      end
    end
  end
end
