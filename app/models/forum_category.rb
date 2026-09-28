class ForumCategory < ApplicationRecord
  has_many :threads, class_name: "ForumThread", foreign_key: :category_id,
                     dependent: :destroy
  has_many :posts, through: :threads, source: :posts

  validates :name, presence: true, uniqueness: true
end
