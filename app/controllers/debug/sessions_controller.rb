module Debug
  class SessionsController < ApplicationController
    allow_unauthenticated_access
    before_action :gate

    def show
      render json: {
        auth: {
          signed_in:       authenticated?,
          current_user:    current_user && { id: current_user.id, email_address: current_user.email_address, created_at: current_user.created_at },
          current_session: Current.session && { id: Current.session.id, created_at: Current.session.created_at, user_agent: Current.session.user_agent, ip_address: Current.session.ip_address }
        },
        request: {
          session_id_cookie_present: cookies.signed[:session_id].present?,
          remote_ip:                 request.remote_ip,
          host:                      request.host,
          x_forwarded_for:           request.headers["X-Forwarded-For"],
          cf_connecting_ip:          request.headers["CF-Connecting-IP"]
        },
        misc: { rails_env: Rails.env, time: Time.current, time_zone: Time.zone.name }
      }
    end

    private
      def gate
        ok = if Rails.env.development?
          request.local?
        else
          authenticated? && Flipper.enabled?(:debug_session, current_user)
        end
        head :not_found unless ok   # 404, not 403 — don't disclose the endpoint exists
      end
  end
end
