# A player flagging a message for the game's moderators (AD6).
#
# `body` and `sender_name` are snapshotted here at report time, so the report
# survives the underlying message being edited or removed — reading one never
# depends on the message still existing. The references keep its context; the
# admin queue (AD10) works through these rows. Nothing is auto-deleted because
# a message was reported; masking on render (AD7) is the only consequence.
class Report < ApplicationRecord
  belongs_to :game
  # Optional because a reported message can be deleted after the fact — the
  # snapshot below is what the report survives on, not the message row.
  belongs_to :message, optional: true
  belongs_to :reporter, class_name: "User"

  validates :body, :sender_name, presence: true

  # An item the admin has not worked through yet (AD10).
  scope :unresolved, -> { where(resolved_at: nil) }

  def resolved? = resolved_at.present?

  # Copy what there is to know about the message at report time.
  def self.capture(message:, reporter:)
    create!(
      game: message.game,
      message: message,
      reporter: reporter,
      body: message.body,
      sender_name: message.sender&.name.to_s
    )
  end
end
