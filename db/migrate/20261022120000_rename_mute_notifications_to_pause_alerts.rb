class RenameMuteNotificationsToPauseAlerts < ActiveRecord::Migration[8.1]
  def change
    # A rename breaks the old code still running for the seconds a deploy takes
    # (it reads and writes `mute_notifications`). Accepted: the site is behind
    # the launch gate, and the only writes are the pause toggle on the Messages
    # page; a failed toggle during a deploy is retried by pressing it again.
    safety_assured { rename_column :users, :mute_notifications, :pause_alerts }
  end
end
