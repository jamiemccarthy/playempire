class GameReservation < ApplicationRecord
  belongs_to :game
  belongs_to :user

  # Same rules as Country: Empire stores the name in char[20] and looks a
  # country up by an exact strcmp, so it has to fit and match the allowed
  # character set. The name is chosen at reservation time and used by
  # CountryClaim when the game starts.
  validates :country_name, presence: true,
                           length: { maximum: Country::NAME_LENGTH },
                           format: { with: /\A[A-Za-z0-9][A-Za-z0-9_-]*\z/,
                                     message: "may use only letters, digits, hyphen and underscore" }

  validate :country_name_is_not_the_deitys
  validate :country_name_is_unique_in_game
  validate :one_active_reservation_per_user

  scope :active, -> { where(cancelled_at: nil) }
  scope :pending_reminder, -> { active.where(reminded_at: nil) }

  def active? = cancelled_at.nil?
  def reminded? = reminded_at.present?

  def cancel!
    update!(cancelled_at: Time.current)
  end

  private

  def country_name_is_not_the_deitys
    if country_name.present? && country_name.casecmp?(Game::DEITY_NAME)
      errors.add(:country_name, "is reserved")
    end
  end

  # Empire's own uniqueness check spans every country including the deity,
  # and two countries in the same game cannot share a name. A reservation
  # holds a name that will become a country, so the same rule applies now
  # rather than at start time — failing early is better than failing in
  # the start-time job.
  def country_name_is_unique_in_game
    return if country_name.blank?

    conflict = game.countries.exists?(name: country_name) ||
               game.game_reservations.active.where.not(id: id).exists?(country_name: country_name)
    errors.add(:country_name, "is already taken") if conflict
  end

  # Mirrors the partial unique index on (game_id, user_id) WHERE
  # cancelled_at IS NULL. A standard uniqueness validator cannot express
  # the partial condition, so this custom validation checks only active
  # reservations. database_consistency silences the UniqueIndexChecker for
  # this model — see .database_consistency.todo.yml.
  def one_active_reservation_per_user
    return if game_id.nil? || user_id.nil?

    conflict = game.game_reservations.active.where.not(id: id).exists?(user_id: user_id)
    errors.add(:game_id, "you already have a reservation in this game") if conflict
  end
end
