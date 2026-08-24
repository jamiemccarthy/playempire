# Moves `recent` into the gzipped `archive` for any Scrollback grown past
# Scrollback::SWEEP_THRESHOLD, so a long game's transcript does not leave an
# ever-growing plain-text column. Scheduled every couple of minutes; see
# config/recurring.yml.
class ScrollbackSweepJob < ApplicationJob
  queue_as :default

  def perform
    Scrollback.where("octet_length(recent) > ?", Scrollback::SWEEP_THRESHOLD).find_each do |row|
      Scrollback.transaction do
        row.lock!
        row.sweep! if row.due_for_sweep?
      end
    end
  end
end
