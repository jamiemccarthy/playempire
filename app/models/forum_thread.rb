class ForumThread < ApplicationRecord
  belongs_to :category, class_name: "ForumCategory"
  belongs_to :author, class_name: "User"
  has_many :posts, class_name: "ForumPost", foreign_key: :thread_id,
                   dependent: :destroy

  validates :title, presence: true
end
