# One post on the message board (D-42). A global forum, so a post belongs to no
# game — a post may *reference* a finished game for an embed, but that is
# text the author wrote, not ownership. Body is Markdown, rendered through the
# same word lists and moderation as in-game messages.
class ForumPost < ApplicationRecord
  include RecordsSeriousMatches

  belongs_to :thread, class_name: "ForumThread"
  belongs_to :author, class_name: "User"
  has_many :serious_matches, as: :recordable, dependent: :destroy
  has_many :reports, as: :reportable, dependent: :nullify

  MAX_LENGTH = 10_000

  # A browser sends a line break as two characters but counts it as one against
  # a text area's maxlength.
  normalizes :body, with: ->(body) { body.gsub("\r\n", "\n") }

  validates :body, presence: { message: "Say something." },
                   length: { maximum: MAX_LENGTH, message: "That's too long. A post can have at most #{MAX_LENGTH.to_fs(:delimited)} characters." }

  # The moderation rows carry game: nil for forum text (there is none).
  def game = nil

  def moderation_author_name = author&.email_address.to_s
end
