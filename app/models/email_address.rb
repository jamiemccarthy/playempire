class EmailAddress < ApplicationRecord
  encrypts :address

  has_many :users

  # No uniqueness validation: the unique index is what `for` relies on when
  # two requests create the same row at once, and a validation would raise first.
  validates :hmac, presence: true
  validates :address, presence: true

  def self.for(email)
    find_or_create_by!(hmac: EmailIdentity.hmac(email)) { |ea| ea.address = EmailIdentity.canonicalize(email) }
  end

  def self.lookup(email)
    find_by(hmac: EmailIdentity.hmac(email))
  end

  def verified? = verified_at.present?

  def verify!
    update!(verified_at: Time.current) unless verified?
  end

  def disabled? = disabled_at.present?

  def disable!(reason:)
    update!(disabled_at: Time.current, disabled_reason: reason) unless disabled?
  end

  def reenable! = update!(disabled_at: nil, disabled_reason: nil)
end
