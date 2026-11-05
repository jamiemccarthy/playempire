module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :resume_session
    before_action :require_authentication
    helper_method :authenticated?, :current_user
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated? = Current.session.present?
    def current_user   = Current.user

    def redirect_if_authenticated
      redirect_to root_path, notice: "You are already signed in." if authenticated?
    end

    def require_authentication
      authenticated? || request_authentication
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if page_load?
      redirect_to new_session_path
    end

    # Only a page the browser loaded as a whole is somewhere to send the player
    # after signing in. A JSON fetch or a Turbo frame load that arrives signed
    # out (a pane refreshing after the session ended) would otherwise become
    # the redirect target, and Turbo renders nothing for a sign-in form whose
    # redirect ends in JSON. Rails routes HEAD identically to GET, but
    # request.get? returns false for HEAD; Brakeman flags the narrower form as
    # HTTP Verb Confusion.
    def page_load?
      (request.get? || request.head?) && request.format.html? && !turbo_frame_request?
    end

    def resume_session
      Current.ip_address = request.remote_ip
      Current.user_agent = request.user_agent
      if (session_id = cookies.signed[:session_id]) && (s = Session.find_by(id: session_id))
        Current.session = s
        if s.last_used_at.nil? || s.last_used_at < 5.minutes.ago
          s.update_column(:last_used_at, Time.current)
        end
      end
    end

    def start_new_session_for(user)
      user.update_column(:last_login_at, Time.current)
      session = user.sessions.create!
      cookies.signed.permanent[:session_id] = {
        value: session.id, httponly: true, same_site: :lax,
        secure: Rails.env.production?, expires: 1.month.from_now
      }
      Current.session = session
    end

    def terminate_session
      Current.session&.destroy
      cookies.delete(:session_id)
    end
end
