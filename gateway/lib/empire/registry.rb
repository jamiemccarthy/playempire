require "securerandom"

module Empire
  # Raised when a session is asked for that this process does not hold.
  class UnknownSession < StandardError; end

  # Every open Empire session in this process, keyed by game and country.
  #
  # Sessions are held open rather than opened per command, because C_FLASH and
  # C_INFORM only arrive while connected — a parked session gets a telegram
  # pushed the moment it is sent, and an ephemeral one finds out on next
  # connect. The cost is that Empire's own idea of who is online stops being
  # true, which is why Session takes interceptions for the two commands that
  # report it.
  #
  # Each session gets one thread, which does nothing but read. Input arrives on
  # whatever thread the HTTP server hands it to.
  class Registry
    Entry = Struct.new(:id, :game, :country, :session, :thread, :deity, :opened_at,
                       keyword_init: true) do
      def deity? = !!deity
      def alive? = session.phase != :closed
    end

    # `connect` builds a Connection for the game being opened; it receives the
    # game name so it can resolve which Empire server to talk to.
    # `handler_for` builds the Session::Handler that will receive that
    # session's output, given the entry. Both are passed in so this class can
    # be exercised without a socket or an HTTP server.
    #
    # `connect_failed` is called with the game name when opening a session
    # raises a connection error, so the endpoint resolver can drop its cached
    # entry for that game.
    #
    # `trace_for` builds that session's Empire::Trace, or returns nil for no
    # trace, which is the default and what production runs with.
    def initialize(connect:, handler_for:, interceptions: [], silences: [],
                    trace_for: ->(_entry) { nil },
                    connect_failed: ->(_game) { },
                    keepalive_interval: 300, client_id: "empgw/0.1", logger: nil)
      @connect = connect
      @handler_for = handler_for
      @interceptions = interceptions
      @silences = silences
      @trace_for = trace_for
      @connect_failed = connect_failed
      @keepalive_interval = keepalive_interval
      @client_id = client_id
      @logger = logger

      @entries = {}
      @mutex = Mutex.new
      # One per (game, country), so two opens for the same country take turns
      # while opens for different countries log in side by side.
      @open_locks = Hash.new { |locks, key| locks[key] = Mutex.new }
      @keepalive = nil
    end

    def entries = @mutex.synchronize { @entries.values }

    def find(id)
      @mutex.synchronize { @entries[id] } || raise(UnknownSession, "no session #{id}")
    end

    def find_by_country(game:, country:)
      @mutex.synchronize do
        @entries.values.find { |entry| entry.game == game && entry.country == country }
      end
    end

    # Open a session, or return the one already held for this country.
    #
    # Empire allows one playing connection per country and refuses a second, so
    # returning the existing session is the only correct answer here. Evicting
    # the other one is possible — the `kill` login command exists for it — but
    # that has to be a deliberate act by the player, never something that
    # happens because two browser tabs were open.
    #
    # `journal_after` is the highest journal sequence Rails holds for the
    # country, applied whether the session is new or already open, since the
    # session a player types into may have been opened by a background read.
    def open(game:, country:, password:, deity: false, journal_after: nil)
      open_lock = @mutex.synchronize { @open_locks[[ game, country ]] }
      entry = open_lock.synchronize { open_unlocked(game: game, country: country, password: password, deity: deity) }
      entry.session.continue_journal_after(journal_after) if journal_after
      entry
    end

    def send_line(id, text, expect: nil)
      find(id).session.send_line(text, expect: expect)
    end

    # Send a line and wait for its reply, rather than letting the output go to
    # the handler. See Session#run for when that is the right shape.
    def run(id, text, timeout: 30)
      find(id).session.run(text, timeout: timeout)
    end

    # What the play page shows when the gateway shuts down, in place of
    # Empire's "so long...". Every session reopens on the page's next read or
    # command, through #open.
    RESTART_NOTICE = "The site restarted, which closed your connection to the game. " \
                     "It reconnects with your next command."

    # `notice`, if given, is what the session's handler is told in place of
    # the server's goodbye (Session#hang_up).
    def close(id, notice: nil)
      entry = find(id)
      entry.session.hang_up(notice: notice) if entry.session.phase == :playing
      entry.session.close
      forget(entry)
      entry
    end

    def close_all(notice: nil)
      entries.each { |entry| close(entry.id, notice: notice) rescue nil }
    end

    # Send a zero-cost command to every idle session, often enough that the
    # server's max_idle never expires one. `version` costs no BTUs and its
    # output is dropped. It also resets the server's idea of how long the
    # session has been idle, which is a figure the web client overrides anyway.
    def start_keepalive
      @keepalive ||= Thread.new do
        loop do
          sleep @keepalive_interval
          entries.each do |entry|
            next unless entry.alive? && entry.session.idle?

            begin
              entry.session.send_line("version", silent: true)
            rescue RefusedInput, IOError, SystemCallError => error
              log("keepalive failed for session #{entry.id}: #{error.class}")
            end
          end
        end
      end
    end

    def stop_keepalive
      @keepalive&.kill
      @keepalive = nil
    end

    private

    def open_unlocked(game:, country:, password:, deity:)
      existing = find_by_country(game: game, country: country)
      return existing if existing&.alive?

      entry = Entry.new(
        id: SecureRandom.hex(16),
        game: game,
        country: country,
        deity: deity,
        opened_at: Time.now
      )

      session = Session.new(
        connection: @connect.call(game),
        country: country,
        password: password,
        handler: @handler_for.call(entry),
        client_id: @client_id,
        interceptions: @interceptions,
        silences: @silences,
        trace: @trace_for.call(entry)
      )
      entry.session = session
      session.login

      entry.thread = read_loop(entry)
      @mutex.synchronize { @entries[entry.id] = entry }
      entry
    rescue Errno::ECONNREFUSED, Errno::ECONNRESET, Errno::EHOSTUNREACH,
           Errno::ENETUNREACH, IOError, SystemCallError => error
      @connect_failed.call(game)
      raise
    end

    def read_loop(entry)
      Thread.new do
        Thread.current.name = "empire-#{entry.game}-#{entry.country}"
        loop { break unless entry.session.poll }
      rescue ProtocolError, IOError, SystemCallError => error
        # Closing the session closes the socket under this thread, so the read
        # in flight fails. That is the shutdown working, not a fault.
        unless entry.session.phase == :closed
          log("session #{entry.id} ended: #{error.class}: #{error.message}")
        end
      ensure
        forget(entry)
      end
    end

    def forget(entry)
      @mutex.synchronize { @entries.delete(entry.id) }
    end

    def log(message)
      @logger&.info(message)
    end
  end
end
