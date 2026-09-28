# One copy of a Message addressed to one country. The row is created when the
# message is sent and holds that recipient's read state; `read_at` staying nil
# is what makes it "unread", and the two together back the inbox and its unread
# count. A message reaches exactly as many deliveries as it had recipients when
# it was sent — nothing removes a delivery and nothing rewrites who an existing
# message went to.
class MessageDelivery < ApplicationRecord
  belongs_to :message
  belongs_to :recipient, class_name: "Country"

  validates :recipient_id, uniqueness: { scope: :message_id }

  scope :unread, -> { where(read_at: nil) }

  def unread? = read_at.nil?
end
