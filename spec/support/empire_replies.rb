# Replays what a real Empire server and gateway said, instead of replies
# written by hand.
#
# A spec that talks to Empire through EmpireGateway calls
#
#   EmpireReplies.use(self, "game_status_refresher/reads_turn")
#
# before it does anything else. Normally that stubs every EmpireGateway method
# to answer from spec/fixtures/empire/replies/game_status_refresher/reads_turn.json,
# in order: each call must match the next recorded one (same method, same
# arguments apart from the game name, session id and password), and gets back
# what was recorded, or raises the error that was. A call that doesn't match,
# or a recorded call the spec never made, fails the example, so the file
# can't quietly go stale while the code changes around it.
#
# With EMPIRE_RECORD=1 the calls go to a real game instead, and the file is
# rewritten from what came back:
#
#   EMPIRE_RECORD=1 bundle exec rake rspec:claude ARGS="spec/services/game_status_refresher_spec.rb"
#
# Recording needs Docker and the development game images (see
# EmpireReplies::LiveWorld). A spec that needs the world in some state first
# (a country out of sanctuary, say) passes a block, which runs only while
# recording, against the live world, and is not recorded:
#
#   EmpireReplies.use(self, "maps/after_break") do |world|
#     world.country("Freedonia", "break")
#   end
#
# A player's command doesn't answer in the reply to `send_line`: the gateway
# posts Empire's output to Rails afterwards, as separate requests. A request
# spec that sends a line through PlaysController then calls
#
#   replies.deliver_gateway_posts
#
# which posts that output to Internal::EmpireOutputsController, the same way
# the gateway does: while recording, once Empire is back at a prompt, and
# saved as a step in the recording; on replay, from that step.
#
# The `empire-server` skill's references/testing-with-recorded-replies.md
# covers when to use this and how to read a recording.
module EmpireReplies
  DIR = File.expand_path("../fixtures/empire/replies", __dir__)

  # The EmpireGateway methods that reach the gateway. Each is stubbed on
  # replay and recorded while recording.
  METHODS = %i[
    up? open_session send_line run_command sector_map nation distribution news nations
    relations own_relations capture_world close_session sessions
  ].freeze

  # Arguments that differ between the recording and the spec for reasons
  # that don't matter: the spec's game name, the gateway's session ids, and
  # passwords, which are generated and never belong in a file.
  UNMATCHED_ARGUMENTS = %i[game session_id password].freeze

  # Raised for a call the recording doesn't have. Inherits Exception, not
  # StandardError, so the app's own `rescue => e` can't swallow it and turn
  # it into an ordinary failure path.
  class Mismatch < Exception; end # rubocop:disable Lint/InheritException

  def self.recording? = %w[1 true yes].include?(ENV["EMPIRE_RECORD"].to_s.strip.downcase)

  def self.path(name) = File.join(DIR, "#{name}.json")

  # Replaces every stub the spec already put on EmpireGateway (often an
  # `allow(EmpireGateway).to receive(:open_session)` in a shared `before`), so
  # the recording is the only thing answering, and a recording run reaches the
  # real methods rather than calling those stubs.
  #
  # `world:` asks for a recording world built with other game options than
  # LiveWorld::WORLD, such as `{ uses_food: false }`. The recording keeps them,
  # and a replay asking for different ones fails until it is re-recorded.
  def self.use(example, name, world: {}, &setup)
    raise ArgumentError, "a recording is already in use in this example" if @current

    RSpec::Mocks.space.proxy_for(EmpireGateway).reset
    world = JSON.parse(JSON.generate(world))
    @current = recording? ? Recorder.new(example, name, world: world, &setup) : Player.new(example, name, world: world)
  end

  # Called after every example (see the hook at the bottom of this file).
  def self.finish(example)
    current = @current
    @current = nil
    current&.finish(failed: !example.exception.nil?)
  end

  # As JSON would hold them, so a call compares equal to its recording
  # whatever mix of symbols and strings the caller used.
  def self.matched_arguments(arguments)
    JSON.parse(JSON.generate(arguments.except(*UNMATCHED_ARGUMENTS)))
  end

  # Posts the gateway's output to the app, as Empire::RailsClient does, with
  # whatever shared secret the app is reading at the time.
  def self.post_to_rails(example, posts)
    previous = ENV["EMPIRE_GATEWAY_SECRET"]
    secret = previous.presence || "empire-replies"
    ENV["EMPIRE_GATEWAY_SECRET"] = secret
    posts.each do |post|
      path = "/internal/games/#{ERB::Util.url_encode(post.fetch('game'))}" \
             "/countries/#{ERB::Util.url_encode(post.fetch('country'))}/output"
      example.post(path, params: { output: post.fetch("output") }, as: :json,
                         headers: { "Authorization" => "Bearer #{secret}" })
      unless example.response.successful?
        raise Mismatch, "posting recorded gateway output to #{path} got #{example.response.status}"
      end
    end
  ensure
    ENV["EMPIRE_GATEWAY_SECRET"] = previous
  end

  # Answers from a recording.
  class Player
    def initialize(example, name, world: {})
      @example = example
      @name = name
      path = EmpireReplies.path(name)
      unless File.exist?(path)
        raise Mismatch, "No Empire recording at #{path}. Record it with EMPIRE_RECORD=1 (see spec/support/empire_replies.rb)."
      end

      recording = JSON.parse(File.read(path))
      if recording.fetch("world", {}) != world
        raise Mismatch, "#{name} was recorded in a world with #{recording.fetch("world", {}).inspect}, " \
                        "but the spec asks for #{world.inspect}. Re-record it with EMPIRE_RECORD=1."
      end
      @calls = recording.fetch("calls")
      @numbers = recording.fetch("countries", {})
      @position = 0
      METHODS.each do |method|
        example.allow(EmpireGateway).to example.receive(method) { |**arguments| answer(method, arguments) }
      end
    end

    def deliver_gateway_posts
      call = @calls[@position]
      unless call && call["method"] == "gateway_posts"
        expected = call ? describe(call["method"], call["arguments"]) : "nothing more"
        @mismatch = Mismatch.new("#{@name}: step #{@position + 1} was delivering the gateway's output, " \
                                 "but the recording has #{expected}. Re-record it if the spec changed on purpose.")
        raise @mismatch
      end

      @position += 1
      EmpireReplies.post_to_rails(@example, call.fetch("posts"))
    end

    # The number the recording world gave this country, as saved when it was
    # recorded.
    def country_number(name)
      @numbers.fetch(name) do
        raise Mismatch, "#{@name}: the recording has no number for #{name}. Re-record it if the spec changed on purpose."
      end
    end

    def finish(failed:)
      return if failed || @mismatch || @position == @calls.size

      left = @calls.drop(@position).map { |call| describe(call["method"], call["arguments"] || {}) }
      raise Mismatch, "#{@name}: the spec never made these recorded calls: #{left.join(', ')}. " \
                      "Re-record it if the code changed on purpose."
    end

    private

    def answer(method, arguments)
      # After a mismatch, cleanup code (an `ensure` closing the session) makes
      # more calls; answering each with the first mismatch keeps that one in
      # the failure message rather than whatever came after it.
      raise @mismatch if @mismatch

      call = @calls[@position]
      wanted = EmpireReplies.matched_arguments(arguments)
      if call.nil? || call["method"] != method.to_s || call["arguments"] != wanted
        expected = call ? describe(call["method"], call["arguments"]) : "nothing more"
        @mismatch = Mismatch.new("#{@name}: call #{@position + 1} was #{describe(method, wanted)}, " \
                                 "but the recording has #{expected}. Re-record it if the code changed on purpose.")
        raise @mismatch
      end

      @position += 1
      if (error = call["error"])
        raise error.fetch("class").constantize, error.fetch("message")
      end

      call["result"]
    end

    def describe(method, arguments) = "#{method}(#{arguments.map { |key, value| "#{key}: #{value.inspect}" }.join(', ')})"
  end

  # Sends the calls to a real game and writes down what came back.
  class Recorder
    def initialize(example, name, world: {}, &setup)
      require_relative "empire_replies/live_world"

      @example = example
      @name = name
      @calls = []
      @world_options = world
      @world = LiveWorld.instance(world.symbolize_keys)
      setup&.call(@world)
      @world.take_posts

      METHODS.each do |method|
        original = EmpireGateway.method(method)
        example.allow(EmpireGateway).to example.receive(method) do |**arguments|
          record(method, arguments) { original.call(**@world.real_arguments(method, arguments)) }
        end
      end
      @world.point_rails_at_gateway
    end

    # Waits for Empire to finish with the line the spec just sent (back at a
    # prompt: a command prompt, or a question), then posts what the gateway
    # sent since the last delivery.
    def deliver_gateway_posts
      raise "deliver_gateway_posts needs a country session opened first" unless @player

      game, country = @player
      @world.wait_for_prompt(game: game, country: country)
      posts = @world.take_posts
      @calls << { "method" => "gateway_posts", "posts" => posts }
      EmpireReplies.post_to_rails(@example, posts)
    end

    # The number the recording world gives this country (adding it if need
    # be), saved in the recording so a replay answers the same. A spec sets
    # its own country rows to these, so Empire's numbers in what it reads
    # (news, relations) name the spec's countries.
    def country_number(name)
      (@numbers ||= {})[name] = @world.number(name)
    end

    # Saved even when the example failed: what Empire said is still what it
    # said, and replaying it is how the failure gets fixed.
    def finish(failed:)
      @world.restore_rails_settings
      @world.close_sessions

      path = EmpireReplies.path(@name)
      FileUtils.mkdir_p(File.dirname(path))
      recording = { "image" => @world.image }
      recording["world"] = @world_options if @world_options.any?
      recording["countries"] = @numbers if @numbers
      recording["calls"] = @calls
      File.write(path, JSON.pretty_generate(recording) + "\n")
    end

    private

    def record(method, arguments)
      @player = [ arguments[:game], arguments[:country] ] if method == :open_session && !arguments[:deity]
      call = { "method" => method.to_s, "arguments" => EmpireReplies.matched_arguments(arguments) }
      @calls << call
      call["result"] = yield
    rescue EmpireGateway::Error => error
      call["error"] = { "class" => error.class.name, "message" => error.message }
      raise
    end
  end
end

RSpec.configure do |config|
  config.after { |example| EmpireReplies.finish(example) }
end
