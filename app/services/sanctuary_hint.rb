# Explains why Empire called a command "not a legal command" when the real
# reason is that the country is still in sanctuary.
#
# Empire hides any command whose permission bits the country lacks, so a
# sanctuary country typing `map` gets the reply it would get for a typo
# (comtch in empserver src/lib/subs/mtch.c). The command help pane shows the
# hint (D-60), not the transcript (D-61). This works out, from the app's own
# copy of the permission table (EmpireCommands::PrefixResolver), whether the
# word would be a command once the country has typed `break`. It never asks
# Empire anything (D-58).
class SanctuaryHint
  ILLEGAL_COMMAND = /\A"(?<word>.+)" is not a legal command\z/

  # The command a typed word names for a country that has left sanctuary, when
  # the country is still in sanctuary and cannot see that command; otherwise nil.
  def self.command_for(country:, word:)
    return nil if country.nil? || country.broke_sanctuary?

    word = word.to_s.downcase
    return nil if word.empty?
    return nil if resolve(word, sanctuary: true, active: false)

    resolve(word, sanctuary: false, active: true)&.name
  end

  def self.message(word)
    "\"#{word}\" works once you leave sanctuary. Type \"break\" to start playing."
  end

  def self.resolve(word, **context)
    EmpireCommands::PrefixResolver.resolve(word, deity: false, **context)
  rescue EmpireCommands::PrefixResolver::AmbiguousError
    nil
  end
  private_class_method :resolve
end
