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

  # Empire keeps its own copy of this in the clear, same as a country's.
  encrypts :deity_password

  has_many :countries, dependent: :destroy
  has_many :users, through: :countries
  has_many :game_reservations, dependent: :destroy

  # The name reaches the gateway as a URL path segment and identifies an Empire
  # container, so keep it to something that needs no escaping anywhere.
  validates :name, presence: true, uniqueness: true, format: { with: /\A[a-z0-9][a-z0-9-]*\z/ }
  validates :status, inclusion: { in: STATUSES }
  validates :world_x, :world_y, :etu_per_update, :max_btus,
            numericality: { only_integer: true, greater_than: 0 }
  validates :empire_port, numericality: { only_integer: true, greater_than: 0, less_than: 65536 },
                          allow_nil: true
  validates :ending_rule, inclusion: { in: ENDING_RULES }, allow_nil: true
  validates :reminder_offset_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  def running? = status == "running"
  def finished? = status == "finished"
  def pending? = status == "pending"
  def set_up? = set_up_at.present?

  # The password the gateway logs the deity in with: the replacement once
  # setup has run, and Empire's compiled-in default before that.
  def deity_login_password = deity_password.presence || DEITY_STARTING_PASSWORD

  def country_for(user) = countries.find_by(user: user)

  def reservation_for(user) = game_reservations.active.find_by(user: user)

  # The maximum number of players. For a set-up game this is the number of
  # countries fairland placed; for a game still being set up it is zero.
  def seat_cap = countries.count

  def seats_taken = game_reservations.active.count

  def seats_available? = seats_taken < seat_cap

  # Empire refills a country's BTUs instead of refusing a command it cannot
  # afford when BLITZ is on, so the number in every prompt is a figure the
  # player will never actually reach. Worth showing only when it constrains.
  def btus_matter? = !blitz?

  # When the reminder email should go out, relative to starts_at. Returns
  # nil if starts_at is not set.
  def reminder_time
    return nil unless starts_at

    starts_at - reminder_offset_minutes.minutes
  end

  # Where the gateway connects to this game's Empire server. Falls back to
  # the gateway's own env vars when the columns are nil, so the existing
  # single game keeps working without a migration of its row.
  def empire_host_or_env = empire_host.presence || ENV["EMPIRE_SERVER_HOST"].presence || "127.0.0.1"

  def empire_port_or_env
    empire_port.presence || Integer(ENV["EMPIRE_SERVER_PORT"].presence || 6665)
  end

  def to_param = name

  # Record that this game has finished, capturing when, why, and the standings
  # at that moment. The caller is responsible for deciding that the ending
  # rule's condition has been met; this method writes the result.
  def finish!(reason:, standings: nil)
    raise ArgumentError, "#{name} is already finished" if finished?

    update!(
      status: "finished",
      finished_at: Time.current,
      ending_reason: reason,
      standings: standings
    )
  end
end
