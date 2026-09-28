# A serious match is always attached to the text it flags — Message or ForumPost —
# and is destroyed with it (dependent: :destroy), so the polymorphic reference
# cannot be NULL. The columns were added nullable while the table was empty;
# lock them down (AE2).
class NotNullSeriousMatchRecordable < ActiveRecord::Migration[8.1]
  def change
    safety_assured do
      change_column_null :serious_matches, :recordable_id, false
      change_column_null :serious_matches, :recordable_type, false
    end
  end
end
