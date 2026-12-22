# Moderation for the `name` command (D-41). Empire stores a ship's name and
# shows it to every player, so a name with a word that begins with one from the
# moderation lists cannot be masked on render there — it has to be refused before the command
# reaches the server. This runs at the play-input choke point, where Rails (and
# only Rails) can read the `words` table.
#
# A name arrives one of two ways: on the command line (`name <SHIP> <NAME>`),
# or as the answer to the server's "Name? " question, which `name` asks for
# each ship when the line carries no name (src/lib/commands/name.c). At the
# question the whole answer is the name, spaces and all (getstarg).
class NameModeration
  # `name <SHIP> <NAME>`: the name is the third token.
  NAME_TOKEN = 2

  # The question `name` asks for the name itself, as opposed to "Ship(s)? ".
  NAME_QUESTION = "Name?"

  # The refusal sentence for input that would store a listed word in a ship
  # name, or nil. `session` is the EmpireSession the input is going to; when
  # it is waiting on a question, the line is that question's answer.
  def self.refusal(line, session: nil)
    if session&.awaiting_argument?
      return nil unless name_command?(session.running_command)
      return nil unless session.question.to_s.strip.start_with?(NAME_QUESTION)

      refusal_for(line.to_s.strip)
    else
      tokens = line.to_s.strip.split(/\s+/)
      return nil unless name_command?(tokens.first)

      refusal_for(tokens[NAME_TOKEN])
    end
  end

  def self.refusal_for(name)
    return nil if name.blank? || name == "~" # "~" clears a name rather than setting one

    "That name is not allowed. Choose a different one." if Masking.listed_prefix?(name)
  end

  # Empire resolves `name` from a prefix, so anything from the shortest prefix
  # that reaches it up is this command (D-53).
  def self.name_command?(word)
    word = word.to_s.downcase
    word.length >= EmpireCommands::PrefixResolver.minimum_abbreviation("name") && "name".start_with?(word)
  end

  private_class_method :refusal_for, :name_command?
end
