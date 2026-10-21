# The play page's first-session checklist (R-104): the opening moves from the
# how-to-play-empire skill, each ticked once the country's own journal of typed
# commands (`commands` rows) shows it done. It reads only this country's rows
# and never contacts Empire. Nothing here runs a command; a step's button
# prefills the command field and the player sends it (D-57).
class FirstSessionChecklist
  Step = Data.define(:command, :explanation)

  STEPS = [
    Step.new("break", "Leave sanctuary and place your capital. This cannot be undone."),
    Step.new("census", "List your sectors and what is in them."),
    Step.new("map", "Draw the sectors around a location to see what land is nearby."),
    Step.new("explore", "Move military into empty adjacent land to claim it."),
    Step.new("designate", "Set what a sector you own is for, such as a mine or a farm."),
    Step.new("sect", "Show one sector in full: designation, efficiency, people and stockpiles.")
  ].freeze

  def initialize(country)
    @country = country
  end

  # The steps, each paired with whether the country has typed it.
  def steps
    done = done_commands
    STEPS.map { |step| [ step, done.include?(step.command) ] }
  end

  def complete?
    done_commands.size == STEPS.size
  end

  def dismissed?
    @country.checklist_dismissed_at.present?
  end

  # The pane renders only while there is something left to do and the player
  # has not dismissed it.
  def visible?
    !dismissed? && !complete?
  end

  private

  # Empire matches a command word by prefix, so "des" counts as "designate"
  # once it is long enough for Empire to resolve it to that command.
  def done_commands
    @done_commands ||= begin
      words = Command.where(game_id: @country.game_id, country_id: @country.id)
        .distinct.pluck(Arel.sql("lower(split_part(btrim(command), ' ', 1))"))
      STEPS.map(&:command).select do |name|
        minimum = EmpireCommands::PrefixResolver.minimum_abbreviation(name) || name.length
        words.any? { |word| word.length >= minimum && name.start_with?(word) }
      end
    end
  end
end
