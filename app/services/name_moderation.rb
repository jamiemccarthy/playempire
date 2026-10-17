# Moderation for the `name` command (D-41). Empire stores a ship's name and
# shows it to every player, so a name carrying a word from the moderation lists
# cannot be masked on render there — it has to be refused before the command
# reaches the server. This runs at the play-input choke point, where Rails (and
# only Rails) can read the `words` table.
#
# Only the one-line form `name <SHIP> <NAME>` is moderated. Naming through the
# server's "Name? " prompt (typing `name` with no name) answers at an argument
# prompt, which this path cannot tell apart from any other command's question;
# that remains an unmoderated corner.
class NameModeration
  # `name <SHIP> <NAME>`: the name is the third token.
  NAME_TOKEN = 2

  # The refusal sentence for a `name` command that would store a masked word,
  # or nil when the line is not such a command (or carries no name to refuse).
  def self.refusal(line)
    new(line).refusal
  end

  def initialize(line)
    @tokens = line.to_s.strip.split(/\s+/)
  end

  def refusal
    return nil unless name_command?

    name = @tokens[NAME_TOKEN]
    return nil if name.blank? || name == "~" # "~" clears a name rather than setting one

    masked = Masking.mask(name)
    masked == name ? nil : "That name is not allowed. Choose a different one."
  end

  private

  # Empire resolves `name` from its first three characters ("nam" is enough),
  # so anything from a three-letter prefix up is this command.
  def name_command?
    word = @tokens.first.to_s.downcase
    word.length >= 3 && "name".start_with?(word)
  end
end
