module Internal
  # Receives one Empire session's output from the gateway process.
  #
  # Descends from ActionController::API rather than ApplicationController on
  # purpose. ApplicationController enforces the launch gate, which 404s every
  # path but "/" until the site opens, and it requires a modern browser —
  # neither of which applies to a server-to-server call from a process on the
  # private network.
  class EmpireOutputsController < ActionController::API
    before_action :authenticate_gateway

    def create
      delivered = EmpireOutputBroadcast.deliver(
        game: params[:game_name],
        country: params[:country],
        payload: output_params
      )
      return head :unprocessable_content unless delivered

      head :no_content
    end

    private

    def output_params
      params.expect(
        output: [
          :kind, :text, :reason, :detail, :session_id,
          { prompt: [ :type, :text, :minutes, :btus ],
            lines: [ [ :kind, { runs: [ [ :text, :highlight ] ] } ] ] }
        ]
      )
    end

    # The gateway and Rails hold the same secret. It is the only thing standing
    # between this endpoint and anyone who can reach the private network.
    def authenticate_gateway
      expected = ENV["EMPIRE_GATEWAY_SECRET"].to_s
      provided = request.headers["Authorization"].to_s.delete_prefix("Bearer ")

      return if expected.present? &&
                ActiveSupport::SecurityUtils.secure_compare(provided, expected)

      head :unauthorized
    end
  end
end
