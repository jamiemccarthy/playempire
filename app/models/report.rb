# A player flagging a message or a forum post for the moderators (AD6, AE2).
#
# `body` and `sender_name` are snapshotted here at report time, so the report
# survives the underlying text being edited or removed — reading one never
# depends on the record still existing. The references keep its context; the
# admin queue (AD10) works through these rows. Nothing is auto-deleted because
# text was reported; masking on render (AD7) is the only consequence.
class Report < ApplicationRecord
  belongs_to :game, optional: true
  # Polymorphic across Message and ForumPost so one report class and one admin
  # queue serve both (AE2). Optional because the reported text can be deleted
  # after the fact — the snapshot below is what the report survives on.
  belongs_to :reportable, polymorphic: true, optional: true
  belongs_to :reporter, class_name: "User"

  validates :body, :sender_name, presence: true

  # An item the admin has not worked through yet (AD10).
  scope :unresolved, -> { where(resolved_at: nil) }

  def resolved? = resolved_at.present?

  # Copy what there is to know about the reported text at report time. The
  # recordable supplies `body`, `game` (or nil), and `moderation_author_name`.
  def self.capture(recordable:, reporter:)
    create!(
      game: recordable.game,
      reportable: recordable,
      reporter: reporter,
      body: recordable.body,
      sender_name: recordable.moderation_author_name
    )
  end
end
