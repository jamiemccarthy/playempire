class ApplicationController < ActionController::Base
  # First, so its before_actions run before anything else.
  include Authentication

  include Pagy::Method

  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  before_action :enforce_launch_gate

  # Expose the launch state to views: the homepage shows sign-in/sign-up
  # only once the site is launched.
  helper_method :launched?, :recaptcha_site_key

  private

  # The site key the sign-in, sign-up and password-reset pages load Google's
  # reCAPTCHA with, or "" to load nothing. The views call this rather than an
  # instance variable, so a form re-rendered by `create` has the key too. Same
  # flag as RecaptchaVerifier.
  def recaptcha_site_key
    return "" unless Rails.application.config.x.enable_recaptcha == true

    ENV["RECAPTCHA_SITE_KEY"].to_s
  end

  # A player with no country in this game is sent to its page, which shows
  # where they stand: a reservation form while it's pending, a join form while
  # it's running and open to new players (D-64), the standings once it's
  # finished.
  def redirect_without_country(game)
    redirect_to game_path(game), alert: "You don't have a country in this game."
  end

  # Until the launch flag is on, the site shows only the coming-soon page and
  # every other path 404s. Development always sees the real app, so this never
  # gets in the way locally. An admin can reach any path while the gate is
  # down, so they can set up games and enable the flag themselves.
  def enforce_launch_gate
    return if launched? || Rails.env.development?
    return if current_user&.admin?

    if request.path == "/"
      render "homepage/coming_soon", status: :ok
    else
      raise ActionController::RoutingError, "Not Found"
    end
  end

  # Enable in production with `kamal console`, then at the Rails console prompt:
  #   Flipper.enable(:f202608_launched)
  def launched?
    Flipper.enabled?(:f202608_launched)
  end

  # Adds fields the default process_action payload omits to the
  # "Completed #action" log entry. It is the only line logged per request:
  # Thruster's own request lines are turned off in config/deploy.yml.
  def append_info_to_payload(payload)
    super
    payload[:remote_addr]         = request.remote_ip
    payload[:user_agent]          = request.user_agent
    payload[:resp_content_type]   = response.content_type
    payload[:resp_content_length] = response.content_length
  end
end
