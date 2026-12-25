class ForumThread < ApplicationRecord
  include RecordsSeriousMatches

  belongs_to :category, class_name: "ForumCategory"
  belongs_to :author, class_name: "User"
  has_many :posts, class_name: "ForumPost", foreign_key: :thread_id,
                   dependent: :destroy
  has_many :serious_matches, as: :recordable, dependent: :destroy

  MAX_TITLE_LENGTH = 150

  validates :title, presence: { message: "Give the thread a title." },
                    length: { maximum: MAX_TITLE_LENGTH, message: "That title is too long. It can have at most #{MAX_TITLE_LENGTH} characters." }

  # The moderation rows carry game: nil for forum text (there is none).
  def game = nil

  def moderated_text = title
  def moderation_author_name = author&.email_address.to_s
end
