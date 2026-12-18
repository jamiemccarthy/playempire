# A sign-up that has no account yet. Its email address is plain text, so the row
# is deleted as soon as the account exists (Signup::PasswordsController#create)
# or its link has expired (PurgeExpiredSignupSessionsJob).
class SignupSession < ApplicationRecord
  EXPIRY = 24.hours

  # Unused. Ignored so that a later migration can drop the column while the
  # release before it is still running.
  self.ignored_columns += [ "consumed_at" ]

  has_secure_password validations: false   # password_digest is set in step 3, then copied to User

  attr_reader :raw_token

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true
  validates :token_digest, presence: true, uniqueness: true
  validates :expires_at, presence: true

  before_validation on: :create do
    @raw_token        = SecureRandom.urlsafe_base64(32)
    self.token_digest ||= self.class.digest(@raw_token)
    self.expires_at   ||= EXPIRY.from_now
  end

  scope :active,  -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def self.find_active_by_token(token)
    return nil if token.blank?
    active.find_by(token_digest: digest(token))
  end
end
