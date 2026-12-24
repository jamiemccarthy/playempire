# Reads the new-game form (app/views/shared/_game_options_fields.html.erb)
# into a GameOptions, for the admin's form and the player's alike. Raises
# GameOptions::Invalid on anything it can't read.
module GameOptionsParams
  extend ActiveSupport::Concern

  GAME_OPTION_FIELDS = %i[name num_countries world_x world_y sectors_per_country mountain_percent
                          coast_percent islands_per_country island_size etu_per_update max_btus update_minutes blitz uses_food starts_at ends_at time_zone
                          ending_rule reminder_offset_minutes opens_utc_hour closes_utc_hour].freeze

  private

  def game_options_from_params
    game_params = params.expect(game: GAME_OPTION_FIELDS)
    zone = zone_for(game_params)
    GameOptions.new(
      name: game_params[:name],
      num_countries: game_params[:num_countries].to_i,
      world_x: game_params[:world_x].to_i,
      world_y: game_params[:world_y].to_i,
      sectors_per_country: game_params[:sectors_per_country].to_i,
      mountain_percent: game_params[:mountain_percent].to_i,
      coast_percent: game_params[:coast_percent].to_i,
      islands_per_country: game_params[:islands_per_country].to_i,
      island_size: game_params[:island_size].to_i,
      etu_per_update: game_params[:etu_per_update].to_i,
      max_btus: game_params[:max_btus].to_i,
      update_minutes: game_params[:update_minutes].to_i,
      blitz: game_params[:blitz] == "1",
      uses_food: game_params[:uses_food] == "1",
      opens_utc_hour: game_params[:opens_utc_hour].to_i,
      closes_utc_hour: game_params[:closes_utc_hour].to_i,
      starts_at: parse_time(zone, game_params[:starts_at]),
      ends_at: parse_time(zone, game_params[:ends_at]),
      ending_rule: game_params[:ending_rule].presence,
      reminder_offset_minutes: game_params[:reminder_offset_minutes].to_i
    )
  end

  # The IANA zone name the form's browser reported (e.g. "America/New_York"),
  # used to read the local start and end times. Needed only when a time was
  # typed; a missing or unknown name is refused rather than read as UTC.
  def zone_for(game_params)
    return nil if game_params[:starts_at].blank? && game_params[:ends_at].blank?

    name = game_params[:time_zone].to_s
    zone = Time.find_zone(name) if name.present?
    return zone if zone

    raise GameOptions::Invalid,
          "Couldn't tell which time zone your browser is in (got #{name.inspect}), " \
          "so the start and end times can't be read. Reload the page and try again."
  end

  # Reads a datetime-local value ("2026-10-21T19:00") as a wall-clock time in
  # the given zone, which resolves the UTC offset in force on that date.
  def parse_time(zone, value)
    return nil if value.blank?

    zone.parse(value) or raise ArgumentError
  rescue ArgumentError
    raise GameOptions::Invalid, "#{value.inspect} is not a date and time"
  end
end
