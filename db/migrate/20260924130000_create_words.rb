# Room to store the two moderation word lists, editable by an admin through
# the Rails console (D-41).
#
# Each row is one word plus which list it belongs to (`kind`). The lists start
# empty — there is deliberately no seed, because the words themselves are a
# curation choice and should not be committed to a source-controlled repo.
# An admin adds them in the console, e.g.
#   Word.create!(kind: :replaceable, word: "damn")
#   Word.create!(kind: :serious, word: "bastard")
class CreateWords < ActiveRecord::Migration[8.1]
  def change
    create_table :words do |t|
      t.integer :kind, null: false, default: 0
      t.string :word, null: false
      t.timestamps

      t.index [ :kind, :word ], unique: true
    end
  end
end
