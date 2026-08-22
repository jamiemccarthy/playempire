class Game < ApplicationRecord
  STATUSES = %w[pending running stopped finished].freeze

  has_many :countries, dependent: :destroy
  has_many :users, through: :countries

  # The name reaches the gateway as a URL path segment and identifies an Empire
  # container, so keep it to something that needs no escaping anywhere.
  validates :name, presence: true, uniqueness: true, format: { with: /\A[a-z0-9][a-z0-9-]*\z/ }
  validates :status, inclusion: { in: STATUSES }
  validates :world_x, :world_y, :etu_per_update, :max_btus,
            numericality: { only_integer: true, greater_than: 0 }

  def running? = status == "running"

  def country_for(user) = countries.find_by(user: user)

  # Empire refills a country's BTUs instead of refusing a command it cannot
  # afford when BLITZ is on, so the number in every prompt is a figure the
  # player will never actually reach. Worth showing only when it constrains.
  def btus_matter? = !blitz?

  def to_param = name
end
