class ForumThread < ApplicationRecord
  belongs_to :category, class_name: "ForumCategory"
  belongs_to :author, class_name: "User"
  has_many :posts, class_name: "ForumPost", foreign_key: :thread_id,
                   dependent: :destroy

  MAX_TITLE_LENGTH = 150

  validates :title, presence: { message: "Give the thread a title." },
                    length: { maximum: MAX_TITLE_LENGTH, message: "That title is too long. It can have at most #{MAX_TITLE_LENGTH} characters." }
end
