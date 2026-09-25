# One post on the message board (AE1). A global forum, so a post belongs to no
# game — a post may *reference* a finished game for an embed (AE3), but that is
# text the author wrote, not ownership. Body is Markdown, rendered through the
# same word lists and moderation as in-game messages (AE2).
class ForumPost < ApplicationRecord
  include RecordsSeriousMatches

  belongs_to :thread, class_name: "ForumThread"
  belongs_to :author, class_name: "User"
  has_many :serious_matches, as: :recordable, dependent: :destroy
  has_many :reports, as: :reportable, dependent: :nullify

  validates :body, presence: true

  # The moderation rows carry game: nil for forum text (there is none).
  def game = nil

  def moderation_author_name = author&.email_address.to_s
end
