# One look at a game container whose Docker restart count had changed since
# the last look (D-73). `restart_count` is Docker's count as seen then;
# `restarts` is how many of those are new. Docker resets its count when the
# container is started by request, so a count lower than the last one starts
# over: all of it is new, and a reset to zero is kept with no new restarts, so
# the next crash is measured from there.
class ContainerRestart < ApplicationRecord
  belongs_to :game

  validates :restart_count, :restarts, numericality: { only_integer: true, greater_than_or_equal_to: 0 }

  # New restarts per game between `from` and `to`, as { game => count },
  # leaving out games with none.
  def self.counts_between(from, to)
    totals = where(created_at: from...to).group(:game_id).sum(:restarts).select { |_id, count| count.positive? }
    games = Game.where(id: totals.keys).index_by(&:id)
    totals.to_h { |game_id, count| [ games.fetch(game_id), count ] }
  end

  # Records each listed game container whose restart count differs from the
  # last one recorded for its game. `containers` is ContainerManager#list.
  def self.record(containers)
    games = Game.where(container_name: containers.map { |container| container[:name] }).index_by(&:container_name)
    containers.each do |container|
      game = games[container[:name]]
      next unless game

      count = container[:restart_count].to_i
      last = game.container_restarts.order(:created_at, :id).last&.restart_count || 0
      next if count == last

      game.container_restarts.create!(restart_count: count, restarts: count > last ? count - last : count)
    end
  end
end
