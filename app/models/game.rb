class Game < ApplicationRecord
  STATUSES = %w[pending running stopped finished].freeze

  # Empire's deity country, number 0. The name and the starting password are
  # both compiled in, so every server in the world begins with the same pair
  # and the first thing setup does is replace the password.
  DEITY_NAME = "POGO".freeze
  DEITY_STARTING_PASSWORD = "peter".freeze

  # Empire keeps its own copy of this in the clear, same as a country's.
  encrypts :deity_password

  has_many :countries, dependent: :destroy
  has_many :users, through: :countries

  # The name reaches the gateway as a URL path segment and identifies an Empire
  # container, so keep it to something that needs no escaping anywhere.
  validates :name, presence: true, uniqueness: true, format: { with: /\A[a-z0-9][a-z0-9-]*\z/ }
  validates :status, inclusion: { in: STATUSES }
  validates :world_x, :world_y, :etu_per_update, :max_btus,
            numericality: { only_integer: true, greater_than: 0 }
  validates :empire_port, numericality: { only_integer: true, greater_than: 0, less_than: 65536 },
                          allow_nil: true

  def running? = status == "running"

  def set_up? = set_up_at.present?

  # The password the gateway logs the deity in with: the replacement once
  # setup has run, and Empire's compiled-in default before that.
  def deity_login_password = deity_password.presence || DEITY_STARTING_PASSWORD

  def country_for(user) = countries.find_by(user: user)

  # Empire refills a country's BTUs instead of refusing a command it cannot
  # afford when BLITZ is on, so the number in every prompt is a figure the
  # player will never actually reach. Worth showing only when it constrains.
  def btus_matter? = !blitz?

  # Where the gateway connects to this game's Empire server. Falls back to
  # the gateway's own env vars when the columns are nil, so the existing
  # single game keeps working without a migration of its row.
  def empire_host_or_env = empire_host.presence || ENV["EMPIRE_SERVER_HOST"].presence || "127.0.0.1"

  def empire_port_or_env
    empire_port.presence || Integer(ENV["EMPIRE_SERVER_PORT"].presence || 6665)
  end

  def to_param = name
end
