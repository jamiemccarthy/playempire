module Empire
  # Turns one session's output into posts to Rails.
  #
  # A batch is posted when the server prompts, which is exactly one post per
  # Empire command and the natural unit for a Turbo Stream append. Everything
  # asynchronous — a telegram arriving, a country declaring war — is posted the
  # moment it lands, because waiting for a prompt that may be minutes away
  # would defeat the point of holding the session open.
  class OutputHandler < Session::Handler
    def initialize(entry:, client:)
      @entry = entry
      @client = client
    end

    def batch(lines:, prompt:)
      post(kind: "batch", lines: lines, prompt: prompt)
    end

    def flash(text:)
      post(kind: "flash", text: text)
    end

    def inform(text:)
      post(kind: "inform", text: text)
    end

    def closed(text:)
      post(kind: "exit", text: text)
    end

    def refused(reason:, detail:)
      post(kind: "refused", reason: reason.to_s, detail: detail)
    end

    private

    def post(payload)
      @client.post_output(
        game: @entry.game,
        country: @entry.country,
        session_id: @entry.id,
        payload: payload
      )
    end
  end
end
