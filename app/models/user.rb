class User < ApplicationRecord
  has_secure_password

  has_many :sessions,        dependent: :destroy
  has_many :password_resets, dependent: :destroy

  # One country per game, many games — the unique index is on
  # (game_id, user_id), not on user_id. `nullify` because a country outlives
  # the player who held it: it belongs to its game, and letting go of it puts
  # it back in the pool for the next claim to rename and take.
  has_many :countries, dependent: :nullify
  has_many :games, through: :countries
  has_many :game_reservations, dependent: :destroy
  # Games this user created, as an admin or a player (D-85). `nullify`, the
  # same as the foreign key: a game outlives the account that made it.
  has_many :created_games, class_name: "Game", foreign_key: :created_by_id,
                           inverse_of: :created_by, dependent: :nullify
  has_many :initiated_blocks, class_name: "Block", foreign_key: :blocker_id, dependent: :destroy
  has_many :received_blocks, class_name: "Block", foreign_key: :blocked_id, dependent: :destroy

  # NOT `email_address` — an association of that name would shadow the delegated
  # getter/setter below and silently win. See app/lib/email_identity.rb.
  # `belongs_to` is required by default, so presence of the email is validated
  # automatically. `email_address_id` is a real column, so the built-in
  # uniqueness validator applies to it directly (it can't apply to the delegated
  # `email_address` attribute, which has no backing column).
  belongs_to :email_address_record, class_name: "EmailAddress", foreign_key: :email_address_id
  validates :email_address_id, uniqueness: true

  validates :password, length: { minimum: 8 }, if: -> { password.present? }

  # How many of the games this user created may be pending or running at once
  # (D-85). The column defaults to 2; change it per user from the console.
  validates :max_pending_or_running_games, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # [T] The public name a player gives themselves, shown on the forum. Set once
  # by the player (AccountsController refuses a second time); only an admin
  # changes it after that.
  DISPLAY_NAME_LENGTH = 3..NameFormat::MAX_LENGTH
  RESERVED_DISPLAY_NAMES = %w[admin administrator deity pogo playempire moderator].freeze

  normalizes :display_name, with: ->(name) { NameFormat.normalize(name).presence }
  validates :display_name, length: { in: DISPLAY_NAME_LENGTH },
                           format: { with: NameFormat::PATTERN, message: NameFormat::MESSAGE },
                           uniqueness: { case_sensitive: false },
                           allow_nil: true
  # Only when it changes, so a user never fails to save because a word was
  # added to a list after they chose their name.
  validate :display_name_allowed, if: :will_save_change_to_display_name?

  # Public string accessor — every controller/view/mailer/factory keeps using
  # `user.email_address` / `user.email_address = "x@y.com"` unchanged.
  def email_address = email_address_record&.address

  def email_address=(value)
    value = value.to_s.strip.downcase
    self.email_address_record = value.present? ? EmailAddress.for(value) : nil
  end

  # Whether a block stands between me and another player, in either direction.
  def blocked_with?(other) = Block.between?(self, other)

  # Games this player has played in: every country they hold. A country is
  # only ever claimed as its game starts or once it is running, so each one
  # is a game that started.
  def games_started_count = countries.count

  def games_finished_count = countries.joins(:game).where(games: { status: "finished" }).count

  # Finished games this player won: their country is first in the standings
  # (most sectors) and alone there, so a tie at the top is nobody's win.
  def games_won_count
    countries.joins(:game).where(games: { status: "finished" }).includes(:game).to_a.count do |country|
      top, runner_up = country.game.standings.to_a.first(2)
      top && top["number"] == country.number &&
        (runner_up.nil? || top["sectors"].to_i > runner_up["sectors"].to_i)
    end
  end

  # Users with a session used since `since`, most recent first. Each carries
  # `last_active_at`, its latest session use (stamped at most every 5 minutes).
  def self.active_since(since)
    joins(:sessions).where(sessions: { last_used_at: since.. })
      .group(:id).select("users.*, MAX(sessions.last_used_at) AS last_active_at")
      .order("last_active_at DESC")
  end

  private

  def display_name_allowed
    return if display_name.nil?

    if RESERVED_DISPLAY_NAMES.include?(display_name.downcase)
      errors.add(:display_name, "is reserved")
    elsif Masking.listed_prefix?(display_name)
      errors.add(:display_name, "is not allowed. Choose a different one.")
    end
  end
end
