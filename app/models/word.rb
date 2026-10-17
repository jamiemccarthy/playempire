# One word in one of the two moderation lists (D-41), stored in the database so
# an admin edits them through ActiveRecord CRUD rather than a committed file.
# `serious` is the non-switchable list whose matches are recorded for
# moderation; `replaceable` is the reader-preference list. The lists start
# empty; nothing is ever seeded.
class Word < ApplicationRecord
  enum :kind, { replaceable: 0, serious: 1 }

  validates :word, presence: true, uniqueness: { scope: :kind }
end
