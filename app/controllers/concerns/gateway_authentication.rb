module GatewayAuthentication
  extend ActiveSupport::Concern

  private

  # The gateway and Rails hold the same secret. It is the only thing standing
  # between these endpoints and anyone who can reach the private network.
  def authenticate_gateway
    expected = ENV["EMPIRE_GATEWAY_SECRET"].to_s
    provided = request.headers["Authorization"].to_s.delete_prefix("Bearer ")

    return if expected.present? &&
              ActiveSupport::SecurityUtils.secure_compare(provided, expected)

    head :unauthorized
  end
end
