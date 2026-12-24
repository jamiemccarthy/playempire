# Creates a game for a player (D-85): checks the player's choices against
# BOUNDS and the three caps, then hands off to GameOrchestrator. The admin's
# form calls GameOrchestrator directly and skips all of this.
#
#   PlayerGameCreation.new(user: current_user, options: options).call
#
# Raises Refused, with a message for the player, when a check fails.
class PlayerGameCreation
  class Refused < StandardError; end

  # [T] The range each number on the player's form may take. Kept here so the
  # form can read them for its min and max attributes.
  BOUNDS = {
    num_countries: 1..20,
    world_x: 16..128,
    world_y: 16..128,
    sectors_per_country: 10..1000,
    mountain_percent: 0..30,
    coast_percent: 0..50,
    islands_per_country: 0..6,
    island_size: 1..10,
    update_minutes: 10..10_080,
    etu_per_update: 1..1000,
    max_btus: 1..10_000,
    reminder_offset_minutes: 0..10_080
  }.freeze

  # [D] Neither side of the world can be more than this many times the other.
  MAX_SIDE_RATIO = 2

  # [T] How soon and how far ahead a player can schedule the start. A player
  # must choose a time: there is no "start as soon as setup finishes". A
  # pending game holds a container and a slot, so a start far off would waste
  # both.
  EARLIEST_START = 10.minutes
  LATEST_START = 30.days

  # Allowance for the browser's clock and the time the request takes, so a
  # start the form accepted as EARLIEST_START away isn't refused here.
  START_CLOCK_SLACK = 15.seconds

  # Postgres advisory lock key that serializes player game creation, so two
  # requests can't both read a count under a cap and both create a game.
  LOCK_KEY = Zlib.crc32("player_game_creation")

  def initialize(user:, options:)
    @user = user
    @options = options
  end

  def call
    refusals = bound_refusals
    raise Refused, refusals.join(" ") if refusals.any?

    Game.transaction do
      # Held until the transaction ends, so it is safe through Neon's pooler,
      # where a session-level lock can be released on another connection.
      Game.connection.execute("SELECT pg_advisory_xact_lock(#{LOCK_KEY})")
      refuse_over_caps!
      GameOrchestrator.new(options, created_by: user).call
    end
  end

  private

  attr_reader :user, :options

  def bound_refusals
    refusals = BOUNDS.filter_map do |attr, range|
      value = options.public_send(attr)
      "#{label(attr)} must be from #{range.min} to #{range.max} (got #{value})." unless range.cover?(value)
    end

    shorter, longer = [ options.world_x, options.world_y ].minmax
    if longer > shorter * MAX_SIDE_RATIO
      refusals << "World width and height must be within a factor of #{MAX_SIDE_RATIO} of each other " \
                  "(got #{options.world_x}\u00d7#{options.world_y})."
    end

    # On more land than this fairland fails, and the game never finishes
    # setting up.
    largest = WorldLand.new(world_x: options.world_x, world_y: options.world_y,
                            num_countries: options.num_countries, islands: options.islands_per_country,
                            island_size: options.island_size).largest_per_country
    if options.sectors_per_country > largest
      refusals << "A #{options.world_x}\u00d7#{options.world_y} world with #{options.num_countries} " \
                  "#{"country".pluralize(options.num_countries)} has room for at most #{largest} sectors of land " \
                  "per country (got #{options.sectors_per_country}). " \
                  "Make the world bigger, or choose fewer countries, sectors or small islands."
    end

    # GameOptions stores a blank start, or one in the last hour, as nil.
    if options.starts_at.nil? || options.starts_at < (EARLIEST_START - START_CLOCK_SLACK).from_now
      refusals << "The start time must be at least #{EARLIEST_START.inspect} from now."
    elsif options.starts_at > LATEST_START.from_now
      refusals << "The start time can be at most #{LATEST_START.inspect} from now."
    end

    refusals
  end

  def refuse_over_caps!
    mine = Game.pending_or_running.where(created_by: user).count
    if mine >= user.max_pending_or_running_games
      raise Refused, "You already have #{mine} #{"game".pluralize(mine)} pending or running, " \
                     "which is your limit. End one to start another."
    end

    if Game.pending_or_running.count >= Game::MAX_PENDING_OR_RUNNING_GAMES
      raise Refused, "The server is full right now. Try again when a game finishes."
    end

    if Game.where(created_by: user, created_at: 24.hours.ago..).count >= Game::PLAYER_CREATIONS_PER_DAY
      raise Refused, "You've created #{Game::PLAYER_CREATIONS_PER_DAY} games in the last day. Try again tomorrow."
    end
  end

  def label(attr)
    {
      num_countries: "Number of countries",
      world_x: "World width",
      world_y: "World height",
      sectors_per_country: "Sectors per country",
      mountain_percent: "Mountains",
      coast_percent: "Jagged coasts",
      islands_per_country: "Small islands per country",
      island_size: "Sectors per small island",
      update_minutes: "Minutes between updates",
      etu_per_update: "ETUs per update",
      max_btus: "Maximum BTUs",
      reminder_offset_minutes: "Reminder lead time in minutes"
    }.fetch(attr)
  end
end
