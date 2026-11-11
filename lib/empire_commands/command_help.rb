# frozen_string_literal: true

require_relative "command_table"
require_relative "prefix_resolver"
require_relative "form_parser"
require_relative "glossary"
require_relative "line_words"
require_relative "argument_validator"
require_relative "value_types"

module EmpireCommands
  # What the command help pane shows for a typed line, worked out from the
  # line alone: which command it names, that command's arguments with the one
  # being typed marked, and the first typed word that can't be what its
  # argument needs. It never asks Empire anything (D-58).
  #
  # The play page does the same work in the browser
  # (app/javascript/command_line_help.js), from the catalog this module
  # builds, so typing sends no request. The two must agree on every line:
  # spec/lib/empire_commands/command_help_parity_spec.rb runs both over the
  # same lines and compares what they return.
  #
  # A plain Ruby module with no Rails dependency.
  module CommandHelp
    # A line naming no command a country in sanctuary can see, but one it
    # could see after `break` (D-60).
    def self.sanctuary_message(word)
      "\"#{word}\" works once you leave sanctuary. Type \"break\" to start playing."
    end

    # Everything the browser needs to do the same work: each command a player
    # can see in sanctuary or once active, in CommandTable order (the order
    # prefix matching walks them), with its arguments parsed from its form and
    # glossed, the rules ArgumentValidator checks words by, and the fixed
    # sets of words some arguments take (ValueTypes), for the context line.
    #
    # `manual_pages` is the set of manual page names that exist; this module
    # doesn't read the filesystem.
    def self.catalog(manual_pages:)
      sanctuary = PrefixResolver.visible_commands(deity: false, sanctuary: true, active: false).map(&:name)
      active = PrefixResolver.visible_commands(deity: false, sanctuary: false, active: true).map(&:name)

      commands = CommandTable::ALL.filter_map do |command|
        next unless sanctuary.include?(command.name) || active.include?(command.name)

        {
          name: command.name,
          form: command.form,
          manual_page: (command.name.downcase if manual_pages.include?(command.name.downcase)),
          sanctuary: sanctuary.include?(command.name),
          active: active.include?(command.name),
          arguments: FormParser.parse(command.form).arguments.map { |arg| catalog_argument(command.name, arg) }
        }
      end

      {
        commands: commands,
        validator: {
          item_letters: ArgumentValidator::ITEM_LETTERS,
          signed_number_commands: ArgumentValidator::SIGNED_NUMBER_COMMANDS,
          kinds: ArgumentValidator::KINDS.transform_values(&:to_s),
          expected: ArgumentValidator::EXPECTED.transform_keys(&:to_s)
        },
        value_types: ValueTypes.catalog
      }
    end

    def self.catalog_argument(command_name, arg)
      entry = {
        name: arg[:name],
        type: arg[:type].to_s,
        optional: arg[:optional],
        repeatable: arg[:repeatable]
      }
      entry[:alternatives] = arg[:alternatives] if arg[:type] == :choice
      value_type = ValueTypes.for(command_name, arg)
      entry[:value_type] = value_type if value_type
      if Glossary.has?(arg[:name])
        gloss = Glossary.for(arg[:name])
        entry[:description] = gloss[:description]
        entry[:manual_page] = gloss[:manual_page]
      end
      entry
    end
    private_class_method :catalog_argument

    # The help for one typed line, as a hash with string keys (the JSON the
    # pane renders):
    #
    #   {}                                 nothing typed
    #   { "info" => true }                 info/help: the pane fetches the manual page
    #   { "error" => "no match" }          no command; "hint" too for a sanctuary country (D-60)
    #   { "command", "form", "manual_page", "arguments" }
    #
    # Each argument carries at most one of three marks:
    #   current — the argument the player is typing, or will type next
    #   invalid — the first typed word that cannot be what its argument needs,
    #             with "problem" saying what was expected
    #   blocked — every argument after an invalid one
    # While any word is invalid, no argument is current.
    #
    # Words are matched to arguments by position, which is how the server reads
    # them, split as the server splits them (LineWords), so a quoted country
    # name is one word. A word with no space after it, or inside a quote not
    # yet closed, is still being typed, so its own argument is current.
    def self.payload(line, catalog:, sanctuary:)
      raw = line.to_s
      input = raw.strip
      return {} if input.empty?

      word = input.split(/\s+/).first.to_s.downcase
      return { "info" => true } if word == "info" || word == "help"

      command = resolve(word, sanctuary: sanctuary, active: !sanctuary)
      return no_match(word, sanctuary) unless command

      entry = catalog[:commands].find { |candidate| candidate[:name] == command.name }
      command_payload(entry, raw.lstrip)
    end

    def self.resolve(word, sanctuary:, active:)
      PrefixResolver.resolve(word, deity: false, sanctuary: sanctuary, active: active)
    rescue PrefixResolver::AmbiguousError
      nil
    end
    private_class_method :resolve

    def self.no_match(word, sanctuary)
      payload = { "error" => "no match" }
      if sanctuary && resolve(word, sanctuary: true, active: false).nil? &&
         resolve(word, sanctuary: false, active: true)
        payload["hint"] = sanctuary_message(word)
      end
      payload
    end
    private_class_method :no_match

    def self.command_payload(entry, input)
      arguments = entry[:arguments]
      typed = LineWords.split(input).drop(1) # drop the command name
      still_typing = typed.any? && (!input.match?(/\s\z/) || LineWords.open_quote?(input))
      current_index = still_typing ? typed.size - 1 : typed.size
      invalid_index, problem = first_invalid(entry[:name], arguments, typed, still_typing)

      marked = arguments.each_with_index.map do |arg, i|
        result = arg.transform_keys(&:to_s)
        result["current"] = invalid_index.nil? && i == current_index
        result["invalid"] = i == invalid_index
        result["blocked"] = !invalid_index.nil? && i > invalid_index
        result["problem"] = problem if i == invalid_index
        result
      end

      { "command" => entry[:name], "form" => entry[:form], "manual_page" => entry[:manual_page], "arguments" => marked }
    end
    private_class_method :command_payload

    # The index of the first typed word that fails its argument's check, and
    # what was expected — or nil. Checking stops at a repeatable argument,
    # since past one the positions no longer line up with the form.
    def self.first_invalid(command_name, arguments, typed, still_typing)
      typed.each_with_index do |word, i|
        arg = arguments[i]
        break if arg.nil?

        complete = !(still_typing && i == typed.size - 1)
        validator_arg = { name: arg[:name], type: arg[:type].to_sym, alternatives: arg[:alternatives] }
        status, problem = ArgumentValidator.check(validator_arg, word, complete:, command: command_name)
        return [ i, "\"#{word}\" is not #{problem}" ] if status == :bad
        break if arg[:repeatable]
      end
      nil
    end
    private_class_method :first_invalid
  end
end
