module Admin
  # Base controller for everything under /admin. Requires a signed-in admin.
  #
  # A non-admin gets a 404, not a 403 — the same anti-enumeration principle
  # the rest of the auth system follows. A signed-in non-admin cannot tell
  # /admin exists.
  class BaseController < ApplicationController
    before_action :require_admin

    private

    def require_admin
      return if current_user&.admin?

      raise ActionController::RoutingError, "Not Found"
    end
  end
end
