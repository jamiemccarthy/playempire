module Empire
  # Turns one session's output into posts to Rails.
  #
  # A batch is posted when the server prompts, which is exactly one post per
  # Empire command and the natural unit for a Turbo Stream append. Everything
  # asynchronous — a telegram arriving, a country declaring war — is posted the
  # moment it lands, because waiting for a prompt that may be minutes away
  # would defeat the point of holding the session open.
  class OutputHandler < Session::Handler
    # The handler for a session: one that posts for a player's, and one that
    # drops everything for a deity session. No page shows the deity's output,
    # and Rails reads what it needs from each command's own reply.
    def self.for(entry:, client:)
      entry.deity? ? Session::Handler.new : new(entry: entry, client: client)
    end

    def initialize(entry:, client:)
      @entry = entry
      @client = client
    end

    def batch(lines:, prompt:, journal: nil)
      payload = { kind: "batch", lines: lines, prompt: prompt }
      payload[:journal] = journal if journal
      post(payload)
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

    # `text` is what the transcript shows. `reason` and `detail` travel with it
    # so the log and Rails can tell which refusal this was and what named it.
    def refused(reason:, detail:, text:)
      post(kind: "refused", reason: reason.to_s, detail: detail, text: text)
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
