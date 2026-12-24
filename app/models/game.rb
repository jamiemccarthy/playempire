class Game < ApplicationRecord
  STATUSES = %w[pending running stopped finished].freeze

  # How a game can end. Chosen at creation time and stored on the game.
  # "scheduled" — the schedule's `until T` fires and the standings at that
  #   moment are the result.
  # "last_standing" — one country is the only one still holding sectors.
  # "admin_declared" — an admin ends the game, always available as a fallback.
  ENDING_RULES = %w[scheduled last_standing admin_declared].freeze

  # Empire's deity country, number 0. The name and the starting password are
  # both compiled in, so every server in the world begins with the same pair
  # and the first thing setup does is replace the password.
  DEITY_NAME = "POGO".freeze
  DEITY_STARTING_PASSWORD = "peter".freeze

  # [T] The most games that can be pending or running at once, across the
  # whole site, before PlayerGameCreation refuses another (D-85). A pending
  # game counts because its container is built as soon as it is created.
  MAX_PENDING_OR_RUNNING_GAMES = 20

  # [T] The most games one player can create in 24 hours, ended or not
  # (D-85). Each creation builds a container and runs fairland, so this stops
  # a loop of creating and ending games.
  PLAYER_CREATIONS_PER_DAY = 5

  # [T] How long a running game can go without a command from any player before
  # its creator is warned, and before GameEnder ends it (D-90).
  IDLE_WARNING_AFTER = 7.days
  IDLE_END_AFTER = 10.days

  # [T] How long a new game's name may be (D-85). The minimum also keeps a
  # name from clashing with a route under /games, such as /games/new.
  NAME_LENGTH = 4..30

  # Names a new game may not take, because they could pass for an official
  # game or a page of the site, or bait a naive player (D-85). Compared after
  # removing hyphens and digits, so "sys-admin" and "admin2" are caught too.
  # Shorter words are left out: NAME_LENGTH already refuses them.
  RESERVED_NAMES = %w[
    abuse account accounts admin administrator admins announce announcement announcements anonymous
    billing bonus championship contact default deity demo empire everyone example
    forum free giveaway gods game games guest help helpdesk hostmaster info information invitation invite
    launch league login logout mail maintenance manual moderator moderators news noreply notice null
    official owner owners password passwords playempire pogo postmaster prize production
    register registration reward rewards root rules sample security server signin signup staff staging status
    superuser support sysadmin sysop system team test testing tournament tutorial
    undefined update updates verified webmaster welcome winner wolfpack
  ].freeze

  # Empire keeps its own copy of this in the clear, same as a country's.
  encrypts :deity_password

  # The admin who declared the game finished (R-77); nil when the evaluator
  # recorded the ending.
  belongs_to :finished_by, class_name: "User", optional: true
  # The admin or player who created the game (D-85); nil for games created
  # before this was recorded.
  belongs_to :created_by, class_name: "User", optional: true, inverse_of: :created_games
  has_many :countries, dependent: :destroy
  has_many :users, through: :countries
  has_many :game_reservations, dependent: :destroy
  has_many :commands, dependent: :destroy
  has_many :messages, dependent: :destroy
  has_many :world_snapshots, dependent: :destroy
  has_many :slices, dependent: :destroy
  has_many :serious_matches, dependent: :destroy
  has_many :planned_capitals, dependent: :destroy
  has_many :container_restarts, dependent: :delete_all
  has_one :game_config, dependent: :delete
  # A report outlives the text it flags (D-41), and the game as well.
  has_many :reports, dependent: :nullify

  # The name reaches the gateway as a URL path segment and identifies an Empire
  # container, so keep it to something that needs no escaping anywhere.
  validates :name, presence: true, uniqueness: true,
                   format: { with: /\A[a-z0-9][a-z0-9-]*\z/,
                             message: "can only have lowercase letters, digits and hyphens, and must start with a letter or digit" }
  # On create only, so a game never fails to save because a word was added to
  # the list after it was named.
  validates :name, length: { in: NAME_LENGTH }, on: :create
  validate :name_allowed, on: :create
  validates :status, inclusion: { in: STATUSES }
  validates :status_before_stop, inclusion: { in: %w[pending running] }, allow_nil: true
  validates :world_x, :world_y, :etu_per_update, :max_btus,
            numericality: { only_integer: true, greater_than: 0 }
  validates :empire_port, numericality: { only_integer: true, greater_than: 0, less_than: 65536 },
                          allow_nil: true
  validates :update_minutes, numericality: { only_integer: true, greater_than: 0 }, allow_nil: true
  validates :ending_rule, inclusion: { in: ENDING_RULES }, allow_nil: true
  validates :reminder_offset_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # Settings that change how this game plays, chosen when it is created (D-71).
  # Free-form, so a game can carry options of its own; each reader below names
  # its key and what a game without that key gets. The jsonb type stores keys
  # as strings, however they were written.
  validate :settings_are_an_object

  # The games that hold a container and count toward the caps on creating
  # games (D-85).
  scope :pending_or_running, -> { where(status: %w[pending running]) }

  # Whether people eat: Empire's NOFOOD 0. A game without the key doesn't use food,
  # which is Empire's compiled-in default.
  def uses_food? = settings.fetch("uses_food", false)

  # Land each country was given when the world was built, home island and small
  # islands together (D-86). Games created before it was a choice all had 34.
  def sectors_per_country = settings.fetch("sectors_per_country", 34)

  # How that land is divided (D-95). A game created before these were choices
  # has two small islands of about two sectors for each country, and no
  # mountains.
  def country_land
    CountryLand.new(sectors: sectors_per_country, islands: settings.fetch("islands_per_country", 2),
                    island_size: settings.fetch("island_size", 2), mountain_percent: settings.fetch("mountain_percent", 0))
  end

  # How jagged its coasts are, from 0 (round islands) to 100.
  def coast_percent = settings.fetch("coast_percent", 10)

  # When the game is open each day (D-91). A game without the keys is open
  # around the clock.
  def play_hours
    PlayHours.new(opens: settings.fetch("opens_utc_hour", 0), closes: settings.fetch("closes_utc_hour", 0))
  end

  # Whether players can give commands. The site is what enforces this: Empire's
  # own game_hours would also refuse the reads that fill the play page.
  def open_for_play?(at: Time.current) = play_hours.open_at?(at)

  # The longest that `count` updates in a row can take, nights included. Nil
  # for a game that doesn't record its interval.
  def time_for_updates(count)
    return nil unless update_minutes

    open_minutes = update_minutes * count
    nights = (open_minutes / play_hours.minutes.to_f).ceil
    (open_minutes + nights * play_hours.closed_minutes).minutes
  end

  def running? = status == "running"
  def finished? = status == "finished"

  # Whether `viewer` may read this game's posthumous history — its snapshots,
  # command journal, and embeds (D-36). Finished games are public; a
  # running game is admin-only so a player cannot see what their opponents
  # were doing.
  def history_visible_to?(viewer)
    finished? || viewer&.admin?
  end
  def pending? = status == "pending"
  def stopped? = status == "stopped"
  def set_up? = set_up_at.present?

  # An admin stopped the game's container (D-32). Only a pending or running
  # game changes status; a finished game's container may be stopped to free
  # memory and the game stays finished.
  def record_stop!
    return unless pending? || running?

    update!(status: "stopped", status_before_stop: status)
  end

  # An admin started the container again: back to the status the game had.
  # A pending game whose starts_at went by while it was stopped missed its
  # GameStartJob (which skips a game that isn't pending), so it gets another.
  def record_start!
    return unless stopped?

    update!(status: status_before_stop || "running", status_before_stop: nil)
    GameStartJob.perform_later(self) if pending? && set_up? && starts_at&.past?
  end

  # The password the gateway logs the deity in with: the replacement once
  # setup has run, and Empire's compiled-in default before that.
  def deity_login_password = deity_password.presence || DEITY_STARTING_PASSWORD

  def country_for(user) = countries.find_by(user: user)

  def reservation_for(user) = game_reservations.active.find_by(user: user)

  # The moment the game began running. A game set up with a starts_at in the
  # future waits as pending and starts at starts_at (GameStartJob); one that
  # starts immediately goes running at set-up. Nil before the world is built.
  def started_running_at
    return nil unless set_up_at
    return set_up_at unless starts_at

    starts_at > set_up_at ? starts_at : set_up_at
  end

  # The time of the most recent command a player ran, read from the command
  # journal. Nil until someone has typed, because the journal skips silent
  # keepalives and password edits.
  def last_command_at
    commands.maximum(:issued_at)
  end

  # When this game last had any sign of a player: its latest command, or its
  # start while nobody has given one. Nil before the world is built.
  def idle_since = [ started_running_at, last_command_at ].compact.max

  # Whether the creator has been warned since the game last had a command. A
  # command makes an earlier warning stop counting.
  def idle_warned? = idle_warned_at.present? && idle_warned_at >= idle_since

  # When a warned game ends if nobody gives a command: the full notice after
  # its warning, however long it had been idle by then. Nil if not warned.
  def idle_ends_at = idle_warned? ? idle_warned_at + (IDLE_END_AFTER - IDLE_WARNING_AFTER) : nil

  # The maximum number of players. For a set-up game this is the number of
  # countries fairland placed; for a game still being set up it is zero.
  def seat_cap = countries.count

  def seats_taken = game_reservations.active.count

  def seats_available? = seats_taken < seat_cap

  # Why a player with no country here can't take one now, or nil when they
  # can (D-64): the game must be running and set up, have a free country, and
  # have no country that has left sanctuary, so a newcomer starts level with
  # everyone. Before the start, players reserve instead.
  def join_refusal
    return "#{name} isn't running." unless running? && set_up?
    return "#{name} is closed to new players: a country has left sanctuary." if countries.where.not(broke_sanctuary_at: nil).exists?
    return "#{name} is full." unless countries.unclaimed.exists?

    nil
  end

  def joinable? = join_refusal.nil?

  # When the reminder email should go out, relative to starts_at. Returns
  # nil if starts_at is not set.
  def reminder_time
    return nil unless starts_at

    starts_at - reminder_offset_minutes.minutes
  end

  # Where the gateway connects to this game's Empire server. When the column
  # is empty this falls back to config.x.empire_default_host: 127.0.0.1
  # locally, and nil in production, where no fallback address is right.
  def empire_host_or_default = empire_host.presence || Rails.application.config.x.empire_default_host

  def empire_port_or_default
    empire_port.presence || 6665
  end

  def to_param = name

  # A short human-readable description of the game's clock state, for the
  # games list. "starts in 3 days", "running, turn 41", "finished 2 days ago".
  def status_in_words
    case status
    when "pending"
      starts_at ? "starts #{relative_time(starts_at)}" : "pending"
    when "running"
      turn ? "running, turn #{turn}" : "running"
    when "finished"
      finished_at ? "finished #{relative_time(finished_at)}" : "finished"
    when "stopped"
      "stopped"
    end
  end

  # "64×32 blitz" or "64×32", for the games list.
  def world_shape
    shape = "#{world_x}\u00d7#{world_y}"
    blitz? ? "#{shape} blitz" : shape
  end

  # Active reservations whose player holds no country here: before the start,
  # every sign-up; after it, any the start couldn't turn into a country. Reads
  # the loaded associations, so preload countries and game_reservations.
  def waiting_reservations
    holders = countries.filter_map(&:user_id)
    game_reservations.select { |reservation| reservation.active? && !holders.include?(reservation.user_id) }
  end

  # How often updates happen in real time, from the schedule's repeating line:
  # "every 45 minutes", "every hour", "every 2 hours", "every 1 hour 30 minutes".
  # A game with no update_minutes (one whose schedule lives outside the app)
  # falls back to the ETUs each update covers.
  def update_frequency
    return "every #{etu_per_update} ETUs" unless update_minutes
    return "every hour" if update_minutes == 60

    hours, minutes = update_minutes.divmod(60)
    parts = []
    parts << "#{hours} #{"hour".pluralize(hours)}" if hours.positive?
    parts << "#{minutes} #{"minute".pluralize(minutes)}" if minutes.positive?
    "every #{parts.join(" ")}"
  end

  # Records the image each listed container was created from on its game, so the
  # row still has it if the container is lost (D-88). `containers` is
  # ContainerManager#list; one whose image Docker didn't give is skipped.
  def self.record_server_images(containers)
    images = containers.to_h { |container| [ container[:name], container[:image] ] }.compact_blank
    where(container_name: images.keys).find_each do |game|
      image = images[game.container_name]
      game.update_columns(server_image: image) if game.server_image != image
    end
  end

  # How far apart a schedule file's updates are, in minutes: the interval of
  # its first repeating line (`every N minutes` or `every N hours`, the two
  # units Empire's parser reads), or, for a game with hours of play, whose
  # updates each have a time and an `every 24 hours` of their own
  # (ScheduleRenderer), the shortest gap between those times. Nil when the
  # schedule has no repeating line.
  def self.update_minutes_in_schedule(content)
    daily = content.to_s.scan(/^[ \t]*\d{4}-\d\d-\d\d (\d\d):(\d\d)[ \t]*\r?\n[ \t]*every 24 hours\b/)
                   .map { |hour, minute| hour.to_i * 60 + minute.to_i }.uniq.sort
    return [ *daily, daily.first + 24 * 60 ].each_cons(2).map { |earlier, later| later - earlier }.min if daily.size > 1

    match = content.to_s.match(/^\s*every\s+(\d+)\s+(minutes|hours)\b/)
    return nil unless match

    match[2] == "hours" ? match[1].to_i * 60 : match[1].to_i
  end

  # Record that this game has finished, capturing when, why, and the standings
  # at that moment, queue stopping its container (D-30), and queue the
  # finished mail to each player (D-82). A game that never started has
  # reservations instead of players, and each of those gets a mail saying it
  # won't be played (D-85). The caller is responsible for deciding that the
  # ending rule's condition has been met; this method writes the result.
  def finish!(reason:, standings: nil, by: nil)
    raise ArgumentError, "#{name} is already finished" if finished?

    never_started = pending?
    update!(
      status: "finished",
      finished_at: Time.current,
      ending_reason: reason,
      standings: standings,
      finished_by: by
    )
    GameContainerStopJob.perform_later(self) if container_name
    countries.where.not(user_id: nil).find_each do |country|
      GameMailer.with(country: country).game_finished.deliver_later
    end
    return unless never_started

    waiting_reservations.each do |reservation|
      GameMailer.with(reservation: reservation).game_called_off.deliver_later
    end
  end

  # The first reason a new game couldn't take this name, as a sentence for the
  # player, or nil when it could.
  def self.name_problem(name)
    game = new(name: name)
    game.valid?
    problem = game.errors.full_messages_for(:name).first
    problem && (problem.end_with?(".") ? problem : "#{problem}.")
  end

  private

  # Refuses a reserved name, and one with a part that begins with a word on
  # either moderation list, so adding a digit or an ending doesn't get it past.
  def name_allowed
    return if name.blank?

    if RESERVED_NAMES.include?(name.delete("-0-9"))
      errors.add(:name, "is reserved. Choose a different one.")
    elsif Masking.listed_prefix?(name)
      errors.add(:name, "is not allowed. Choose a different one.")
    end
  end

  def settings_are_an_object
    unless settings.is_a?(Hash)
      errors.add(:settings, "must be a JSON object")
      return
    end
    unless [ true, false ].include?(settings.fetch("uses_food", false))
      errors.add(:settings, "uses_food must be true or false")
    end
    unless sectors_per_country.is_a?(Integer) && sectors_per_country.positive?
      errors.add(:settings, "sectors_per_country must be a positive whole number")
    end
    land = country_land
    unless [ land.islands, land.mountain_percent, coast_percent ].all? { |number| number.is_a?(Integer) && !number.negative? } &&
        land.island_size.is_a?(Integer) && land.island_size.positive?
      errors.add(:settings, "islands_per_country, mountain_percent and coast_percent must be whole numbers from 0, and island_size from 1")
    end
    unless [ play_hours.opens, play_hours.closes ].all? { |hour| hour.is_a?(Integer) && PlayHours::HOURS.cover?(hour) }
      errors.add(:settings, "opens_utc_hour and closes_utc_hour must be whole numbers from 0 to 23")
    end
  end

  def relative_time(time)
    now = Time.current
    diff = time - now

    if diff < 0
      "#{distance_of_time_in_words(now, time)} ago"
    elsif diff < 1.minute
      "soon"
    else
      "in #{distance_of_time_in_words(now, time)}"
    end
  end

  def distance_of_time_in_words(from, to)
    mins = ((to - from).abs / 60).round
    if mins < 60
      "#{mins} minute#{mins == 1 ? "" : "s"}"
    elsif mins < 1440
      hours = mins / 60
      "#{hours} hour#{hours == 1 ? "" : "s"}"
    else
      days = mins / 1440
      "#{days} day#{days == 1 ? "" : "s"}"
    end
  end
end
