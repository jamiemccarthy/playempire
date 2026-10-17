# The message board (D-42): categories, threads, posts.
#
# A global forum, not one per game — a post can reference a finished game for
# an embed (D-42), but no post is owned by a game. Categories are the board
# structure, threads carry a title, posts carry the Markdown body. Authors are
# signed-in Users; reading is open to anyone, signed in or not.
class CreateForum < ActiveRecord::Migration[8.1]
  def change
    create_table :forum_categories do |t|
      t.string :name, null: false
      t.timestamps
    end
    add_index :forum_categories, :name, unique: true

    create_table :forum_threads do |t|
      t.references :category, null: false, foreign_key: { to_table: :forum_categories }
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.string :title, null: false
      t.timestamps
    end

    create_table :forum_posts do |t|
      t.references :thread, null: false, foreign_key: { to_table: :forum_threads }
      t.references :author, null: false, foreign_key: { to_table: :users }
      t.text :body, null: false
      t.timestamps
    end
  end
end
