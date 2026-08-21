class Session < ApplicationRecord
  belongs_to :user

  validates :user_agent, length: { maximum: 1024 }

  before_create do
    self.ip_address   ||= Current.ip_address
    self.user_agent   ||= Current.user_agent
    self.last_used_at ||= Time.current
  end
end
