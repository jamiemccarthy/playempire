# What the weekly admin email reports (D-73): the week's game container
# crashes, the games created, started and finished in it, and whatever the
# admin dashboard flags when it is sent.
class AdminWeeklySummary
  # [T] How far back each summary reaches.
  PERIOD = 1.week

  attr_reader :from, :to

  def initialize(to: Time.current)
    @to = to
    @from = to - PERIOD
  end

  # { game => new restarts } for games whose container crashed in the period.
  def crashes = @crashes ||= ContainerRestart.counts_between(from, to)

  def created = Game.where(created_at: from...to).order(:created_at)

  # A game starts running at started_running_at, which can be the later of
  # its setup and its scheduled start, so the candidates are filtered here.
  def started
    Game.where(status: %w[running stopped finished]).where.not(set_up_at: nil)
        .select { |game| (from...to).cover?(game.started_running_at) }.sort_by(&:started_running_at)
  end

  def finished = Game.where(finished_at: from...to).order(:finished_at)

  def findings = @findings ||= AdminAnomalies.all
end
