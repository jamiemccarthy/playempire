module Internal
  # Receives one Empire session's output from the gateway process.
  #
  # Descends from ActionController::API rather than ApplicationController on
  # purpose. ApplicationController enforces the launch gate, which 404s every
  # path but "/" until the site opens, and it requires a modern browser —
  # neither of which applies to a server-to-server call from a process on the
  # private network.
  class EmpireOutputsController < ActionController::API
    include GatewayAuthentication

    # Ahoy adds these to every controller. The gateway's calls are not visits,
    # and Ahoy would log each one as an excluded visit.
    skip_before_action :track_ahoy_visit
    skip_around_action :set_ahoy_request_store

    before_action :authenticate_gateway

    def create
      # Plain hashes from here on: the journal stores the lines as JSON, which
      # can't encode ActionController::Parameters.
      output = output_params.to_h

      # A terminal command batch may carry the gateway's journal record for the
      # command that produced it. Persist it as this country's history before
      # the batch goes to the transcript; EmpireOutputBroadcast is blind to the
      # extra key, so the broadcast is unchanged.
      if output[:kind] == "batch" && output[:journal].present?
        CommandJournal.record(
          game: params[:game_name],
          country: params[:country],
          sequence: output[:journal][:sequence],
          issued_at: output[:journal][:issued_at],
          command: output[:journal][:command],
          output: output[:lines],
          intercepted: output[:journal][:intercepted]
        )
      end

      delivered = EmpireOutputBroadcast.deliver(
        game: params[:game_name],
        country: params[:country],
        payload: output
      )
      return head :unprocessable_content unless delivered

      head :no_content
    end

    private

    def output_params
      params.expect(
        output: [
          :kind, :text, :reason, :detail, :session_id,
          { journal: [ :sequence, :command, :issued_at, :intercepted ],
            prompt: [ :type, :text, :command, :minutes, :btus ],
            lines: [ [ :kind, { runs: [ [ :text, :highlight ] ] } ] ] }
        ]
      )
    end
  end
end
