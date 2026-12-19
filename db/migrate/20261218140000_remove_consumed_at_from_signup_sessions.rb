# A sign-up row is deleted once its account exists, so nothing marks it used.
class RemoveConsumedAtFromSignupSessions < ActiveRecord::Migration[8.1]
  def change
    # Safe only once the release whose SignupSession ignores this column is live:
    # the outgoing container must not name it in SQL while this runs. Dropping a
    # column doesn't rewrite the table.
    safety_assured { remove_column :signup_sessions, :consumed_at, :datetime }
  end
end
