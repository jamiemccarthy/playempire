# Recording an admin resolving an item in the moderation queue (AD10). An open
# item is one with a nil `resolved_at`; setting the timestamp is what "what was
# done" means on the queue. Applied to both the reports players raised and the
# auto-recorded serious word hits.
class AddResolvedAtToModeration < ActiveRecord::Migration[8.1]
  def change
    add_column :reports, :resolved_at, :datetime
    add_column :serious_matches, :resolved_at, :datetime
  end
end
