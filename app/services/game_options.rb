# Holds every option for creating a game and renders them into the things that
# must agree: the container environment, the econfig file, and the Game row.
# One set of options renders into all three, so they cannot drift (D-19).
class GameOptions
  class Invalid < StandardError; end

  # The world is the size the new-game form recommends for this many countries
  # of this much land (world_land_controller.js), so the form loads with its
  # own recommendation. Change them together.
  DEFAULTS = {
    world_x: 72,
    world_y: 36,
    etu_per_update: 60,
    max_btus: 640,
    blitz: false,
    uses_food: false,
    update_minutes: 120,
    num_countries: 6,
    sectors_per_country: 34,
    mountain_percent: 10,
    coast_percent: 10,
    islands_per_country: 2,
    island_size: 2,
    opens_utc_hour: 0,
    closes_utc_hour: 0,
    reminder_offset_minutes: 240
  }.freeze

  PRIVNAME = "playempire"
  PRIVLOG = "deity@mail.playempire.net"
  BACKUP_KEEP = "288"
  # [T] The smallest home island a country can have. fairland's own limit is the
  # two sectors a country starts on.
  MIN_HOME_ISLAND = 6
  # [D] The new-game form's start time when it loads: this far ahead, rounded
  # up to the next DEFAULT_START_ROUNDING. Set in the browser, in its zone.
  DEFAULT_START_AHEAD = 1.hour
  DEFAULT_START_ROUNDING = 10.minutes
  # A start time at most this far in the past means "start now", the same as a
  # blank one; further back it is refused, so the admin corrects it.
  PAST_START_LIMIT = 1.hour

  attr_reader :name, :world_x, :world_y, :etu_per_update, :max_btus,
              :blitz, :uses_food, :update_minutes, :starts_at, :ends_at,
              :num_countries, :sectors_per_country, :mountain_percent, :coast_percent,
              :islands_per_country, :island_size, :opens_utc_hour, :closes_utc_hour,
              :ending_rule, :reminder_offset_minutes

  # Rebuilds options that were already checked when the game was created, as
  # GameProvisionJob does on each run. The start time is taken as stored: by
  # now it may be in the past without that meaning "start now".
  def self.restore(**opts)
    new(**opts, restoring: true)
  end

  def initialize(name:, restoring: false, **opts)
    @name = name
    @restoring = restoring
    @world_x = opts.fetch(:world_x, DEFAULTS[:world_x])
    @world_y = opts.fetch(:world_y, DEFAULTS[:world_y])
    @etu_per_update = opts.fetch(:etu_per_update, DEFAULTS[:etu_per_update])
    @max_btus = opts.fetch(:max_btus, DEFAULTS[:max_btus])
    @blitz = opts.fetch(:blitz, DEFAULTS[:blitz])
    @uses_food = opts.fetch(:uses_food, DEFAULTS[:uses_food])
    @update_minutes = opts.fetch(:update_minutes, DEFAULTS[:update_minutes])
    @starts_at = restoring ? opts[:starts_at] : recent_past_as_now(opts[:starts_at])
    @ends_at = opts[:ends_at]
    @num_countries = opts.fetch(:num_countries, DEFAULTS[:num_countries])
    @sectors_per_country = opts.fetch(:sectors_per_country, DEFAULTS[:sectors_per_country])
    @mountain_percent = opts.fetch(:mountain_percent, DEFAULTS[:mountain_percent])
    @coast_percent = opts.fetch(:coast_percent, DEFAULTS[:coast_percent])
    @islands_per_country = opts.fetch(:islands_per_country, DEFAULTS[:islands_per_country])
    @island_size = opts.fetch(:island_size, DEFAULTS[:island_size])
    @opens_utc_hour = opts.fetch(:opens_utc_hour, DEFAULTS[:opens_utc_hour])
    @closes_utc_hour = opts.fetch(:closes_utc_hour, DEFAULTS[:closes_utc_hour])
    @ending_rule = opts[:ending_rule] || default_ending_rule
    @reminder_offset_minutes = opts.fetch(:reminder_offset_minutes, DEFAULTS[:reminder_offset_minutes])
    validate!
  end

  # When the game is open each day (D-91).
  def play_hours = PlayHours.new(opens: opens_utc_hour, closes: closes_utc_hour)

  # The EMPIRE_* env vars the container needs. The image's empire-backup reads
  # EMPIRE_BACKUP_KEEP, and econfig_content fills the econfig template from
  # the rest.
  def container_env
    {
      "EMPIRE_WORLD_X" => world_x.to_s,
      "EMPIRE_WORLD_Y" => world_y.to_s,
      "EMPIRE_ETU_PER_UPDATE" => etu_per_update.to_s,
      "EMPIRE_MAX_BTUS" => max_btus.to_s,
      "EMPIRE_BLITZ" => blitz ? "1" : "0",
      # Empire's option is the negative one: NOFOOD 1 means no food is needed.
      "EMPIRE_NOFOOD" => uses_food ? "0" : "1",
      "EMPIRE_UPDATE_MINUTES" => update_minutes.to_s,
      "EMPIRE_PRIVNAME" => PRIVNAME,
      "EMPIRE_PRIVLOG" => PRIVLOG,
      "EMPIRE_BACKUP_KEEP" => BACKUP_KEEP
    }
  end

  # The land each country gets (D-86, D-95).
  def country_land
    CountryLand.new(sectors: sectors_per_country, islands: islands_per_country, island_size: island_size,
                    mountain_percent: mountain_percent)
  end

  # fairland's arguments: the number of continents, their size, the number of
  # islands, their size, how jagged coasts are and how much land is mountain,
  # both as percentages. One continent, the home island, per country, and the
  # number of islands must be a multiple of the number of continents.
  def fairland_args
    [ num_countries, country_land.home_island, num_countries * islands_per_country, island_size,
      coast_percent, mountain_percent ].map(&:to_s)
  end

  # The rendered econfig file: config/empire/econfig.erb with each EMPIRE_*
  # placeholder replaced by that name's value in container_env. The
  # template is never run as ERB, so nothing is read from the process's ENV.
  def econfig_content
    template = File.read(Rails.root.join("config/empire/econfig.erb"))
    env = container_env
    template.gsub(/<%= ENV\.fetch\("(\w+)"\) %>/) { env[Regexp.last_match(1)] }
  end

  # The ship types every game uses, named by econfig's custom_tables (D-84).
  def ship_types_content
    File.read(Rails.root.join("config/empire/ship_types"))
  end

  # Every option, as keyword arguments to GameOptions.new. GameOrchestrator
  # passes this to GameProvisionJob.
  def to_h
    {
      name: name, world_x: world_x, world_y: world_y, etu_per_update: etu_per_update,
      max_btus: max_btus, blitz: blitz, uses_food: uses_food, update_minutes: update_minutes,
      starts_at: starts_at, ends_at: ends_at, num_countries: num_countries,
      sectors_per_country: sectors_per_country, mountain_percent: mountain_percent, coast_percent: coast_percent,
      islands_per_country: islands_per_country, island_size: island_size,
      opens_utc_hour: opens_utc_hour, closes_utc_hour: closes_utc_hour,
      ending_rule: ending_rule, reminder_offset_minutes: reminder_offset_minutes
    }
  end

  # Attributes for Game.create!. starts_at and ends_at are included only when
  # set, so the Game row matches the options exactly.
  def game_attributes
    attrs = {
      name: name,
      world_x: world_x,
      world_y: world_y,
      etu_per_update: etu_per_update,
      max_btus: max_btus,
      update_minutes: update_minutes,
      blitz: blitz,
      settings: settings,
      status: "pending",
      ending_rule: ending_rule,
      reminder_offset_minutes: reminder_offset_minutes
    }
    attrs[:starts_at] = starts_at if starts_at
    attrs[:ends_at] = ends_at if ends_at
    attrs
  end

  private

  # The hours are left out of a game open around the clock, which is what a
  # game without them gets (Game#play_hours).
  def settings
    settings = { "uses_food" => uses_food, "sectors_per_country" => sectors_per_country,
                 "mountain_percent" => mountain_percent, "coast_percent" => coast_percent,
                 "islands_per_country" => islands_per_country, "island_size" => island_size }
    return settings if play_hours.around_the_clock?

    settings.merge("opens_utc_hour" => opens_utc_hour, "closes_utc_hour" => closes_utc_hour)
  end

  # A start time no more than PAST_START_LIMIT ago becomes nil, which starts
  # the game as soon as setup finishes. Anything else is kept for validate!.
  def recent_past_as_now(time)
    return time unless time.respond_to?(:iso8601)
    return time if time > Time.current
    time >= Time.current - PAST_START_LIMIT ? nil : time
  end

  # fairland refuses numbers outside these.
  def land_errors
    ranges = { mountain_percent: 0..100, coast_percent: 0..100, islands_per_country: 0..99, island_size: 1..99 }
    errors = ranges.filter_map do |attr, range|
      value = public_send(attr)
      "#{attr} must be #{range} (got: #{value.inspect})" unless value.is_a?(Integer) && range.cover?(value)
    end
    return errors << "sectors_per_country must be a whole number (got: #{sectors_per_country.inspect})" unless sectors_per_country.is_a?(Integer)
    return errors if errors.any? || country_land.home_island >= MIN_HOME_ISLAND

    errors << "sectors_per_country must be at least #{country_land.small_islands + MIN_HOME_ISLAND}, " \
              "#{country_land.small_islands} for the small islands and #{MIN_HOME_ISLAND} for a home island " \
              "(got: #{sectors_per_country})"
  end

  def default_ending_rule
    ends_at ? "scheduled" : "admin_declared"
  end

  def validate!
    errors = []

    unless name.is_a?(String) && name.match?(/\A[a-z0-9][a-z0-9-]*\z/)
      errors << "name must match [a-z0-9][a-z0-9-]* (got: #{name.inspect})"
    end

    %i[world_x world_y etu_per_update max_btus].each do |attr|
      val = public_send(attr)
      unless val.is_a?(Integer) && val.positive?
        errors << "#{attr} must be a positive integer (got: #{val.inspect})"
      end
    end

    # Empire's include/econfig-spec.h says both must be even.
    { "World width" => world_x, "World height" => world_y }.each do |side, val|
      errors << "#{side} must be an even number (got #{val})" if val.is_a?(Integer) && val.odd?
    end

    unless update_minutes.is_a?(Integer) && update_minutes.positive?
      errors << "update_minutes must be a positive integer (got: #{update_minutes.inspect})"
    end

    unless num_countries.is_a?(Integer) && (1..99).cover?(num_countries)
      errors << "num_countries must be 1..99 (got: #{num_countries.inspect})"
    end

    errors.concat(land_errors)

    unless [ true, false ].include?(blitz)
      errors << "blitz must be boolean (got: #{blitz.inspect})"
    end

    unless [ true, false ].include?(uses_food)
      errors << "uses_food must be boolean (got: #{uses_food.inspect})"
    end

    unless starts_at.nil? || starts_at.respond_to?(:iso8601)
      errors << "starts_at must be a Time or nil (got: #{starts_at.inspect})"
    end

    unless ends_at.nil? || ends_at.respond_to?(:iso8601)
      errors << "ends_at must be a Time or nil (got: #{ends_at.inspect})"
    end

    if !@restoring && starts_at.respond_to?(:iso8601) && starts_at < Time.current - PAST_START_LIMIT
      errors << "starts_at #{starts_at.utc.iso8601} is more than #{PAST_START_LIMIT.inspect} in the past; " \
                "pick a later time, or leave it blank to start as soon as setup finishes"
    end

    if starts_at && ends_at && ends_at <= starts_at
      errors << "ends_at must be after starts_at (starts_at: #{starts_at.iso8601}, ends_at: #{ends_at.iso8601})"
    end

    errors.concat(play_hours_errors)

    unless Game::ENDING_RULES.include?(ending_rule)
      errors << "ending_rule must be one of #{Game::ENDING_RULES.inspect} (got: #{ending_rule.inspect})"
    end

    unless reminder_offset_minutes.is_a?(Integer) && reminder_offset_minutes >= 0
      errors << "reminder_offset_minutes must be a non-negative integer (got: #{reminder_offset_minutes.inspect})"
    end

    raise Invalid, errors.join("; ") if errors.any?
  end

  # The form checks the same two rules as they are chosen
  # (hours_slider_controller.js, start_time_controller.js).
  def play_hours_errors
    hours = { "opens_utc_hour" => opens_utc_hour, "closes_utc_hour" => closes_utc_hour }
    bad = hours.reject { |_, hour| hour.is_a?(Integer) && PlayHours::HOURS.cover?(hour) }
    return bad.map { |attr, hour| "#{attr} must be 0..23 (got: #{hour.inspect})" } if bad.any?
    return [] if play_hours.around_the_clock?

    errors = []
    # Longer than this and updates couldn't come as often as the game says.
    if update_minutes.is_a?(Integer) && update_minutes > play_hours.minutes
      errors << "Minutes per update can be at most #{play_hours.minutes}, the minutes the game is open each day " \
                "(got #{update_minutes})"
    end
    if starts_at.respond_to?(:iso8601) && !play_hours.open_at?(starts_at)
      errors << "The start time must be during the hours of play"
    end
    errors
  end
end
