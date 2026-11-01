# Serves command help as the player types, so the pane can show what the
# command expects next without waiting for Empire to ask.
#
# This endpoint never touches the Empire server. It reads the typed text,
# resolves the prefix against the command table, and returns the command's
# arguments with glossary entries. The pane debounces requests so this is
# called at most once per pause in typing, not once per keystroke.
#
# When the typed command is `info <topic>` or `help <topic>`, the response
# carries the manual page for that topic instead of argument hints, so the
# pane shows the page the player is asking for.
class CommandHelpController < ApplicationController
  before_action :set_game_and_country

  MANUAL_PAGE_DIR = Rails.root.join("app/views/manual/pages")
  MANUAL_OVERLAY_DIR = Rails.root.join("app/views/manual/overlays")

  # GET /games/:game_name/command_help?input=mov
  def show
    # Kept unstripped for help_payload: a trailing space is how it tells a
    # finished word from one still being typed.
    raw_input = params[:input].to_s
    input = raw_input.strip
    render json: {} and return if input.empty?

    # info/help are intercepted: the pane shows the manual page for the topic.
    word = input.split(/\s+/).first.to_s.downcase
    if word == "info" || word == "help"
      render json: manual_lookup(input) and return
    end

    command = resolve_command(input)

    if command
      render json: help_payload(command, raw_input.lstrip)
    else
      render json: no_match_payload(word)
    end
  end

  private

  # A word no visible command matches. For a country still in sanctuary, a
  # word that an active country could use says so, since Empire's own reply
  # to it reads like a typo (R-111).
  def no_match_payload(word)
    payload = { error: "no match" }
    payload[:hint] = SanctuaryHint.message(word) if SanctuaryHint.command_for(country: @country, word: word)
    payload
  end

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    return if @country

    redirect_without_country(@game)
  end

  def resolve_command(input)
    prefix = input.split(/\s+/).first.to_s.downcase
    return nil if prefix.empty?

    broke = @country&.broke_sanctuary?
    EmpireCommands::PrefixResolver.resolve(
      prefix,
      deity: false,
      sanctuary: !broke,
      active: !!broke
    )
  rescue EmpireCommands::PrefixResolver::AmbiguousError
    nil
  end

  # When the player types `info <topic>` or `help <topic>`, look up the
  # manual page for that topic and return it so the pane can render it.
  def manual_lookup(input)
    topic = input.split(/\s+/, 2)[1]&.strip&.downcase&.gsub(/[^a-z0-9_-]/, "")
    return { info: true, message: "Type a topic name, e.g. 'info move'." } if topic.blank?

    page_path = MANUAL_PAGE_DIR.join("#{topic}.html.erb")
    return { info: true, not_found: topic } unless page_path.exist?

    content = page_path.read
    unless content =~ /\A---\n(.*?)\n---\n(.*)\z/m
      return { info: true, not_found: topic }
    end

    page = YAML.safe_load($1)
    body = $2.sub(/\A<!-- .*? -->\n/, "")

    overlay_path = MANUAL_OVERLAY_DIR.join("#{topic}.html.erb")
    overlay = overlay_path.exist? ? overlay_path.read : nil

    {
      info: true,
      manual_page: {
        name: page["name"],
        title: page["title"] || page["name"],
        klass: page["klass"],
        level: page["level"],
        summary: page["summary"],
        synopsis: page["synopsis"],
        body: body,
        overlay: overlay,
        see_also: page["see_also"]
      }
    }
  end

  # Each argument carries at most one of three marks:
  #   current — the argument the player is typing, or will type next
  #   invalid — the first typed word that cannot be what its argument needs,
  #             with `problem` saying what was expected
  #   blocked — every argument after an invalid one; nothing there counts
  #             until the invalid word is fixed
  # While any word is invalid, no argument is current.
  #
  # Words are matched to arguments by position, which is how the server reads
  # them (player->argp[1], argp[2], ...), split as the server splits them, so a
  # quoted country name is one word. A word with no space after it, or inside
  # a quote not yet closed, is still being typed, so its own argument is
  # current, not the next one.
  def help_payload(command, input)
    parsed = EmpireCommands::FormParser.parse(command.form)
    typed_args = EmpireCommands::LineWords.split(input).drop(1) # drop the command name
    still_typing = typed_args.any? && (!input.match?(/\s\z/) || EmpireCommands::LineWords.open_quote?(input))
    current_index = still_typing ? typed_args.size - 1 : typed_args.size

    invalid_index, problem = first_invalid_argument(command.name, parsed.arguments, typed_args, still_typing)

    arguments = parsed.arguments.map.with_index do |arg, i|
      entry = {
        name: arg[:name],
        type: arg[:type],
        optional: arg[:optional],
        repeatable: arg[:repeatable],
        current: invalid_index.nil? && i == current_index,
        invalid: i == invalid_index,
        blocked: !invalid_index.nil? && i > invalid_index
      }
      entry[:problem] = problem if i == invalid_index

      if arg[:type] == :choice
        entry[:alternatives] = arg[:alternatives]
      end

      if EmpireCommands::Glossary.has?(arg[:name])
        gloss = EmpireCommands::Glossary.for(arg[:name])
        entry[:description] = gloss[:description]
        entry[:manual_page] = gloss[:manual_page]
      end

      entry
    end

    {
      command: command.name,
      form: command.form,
      manual_page: manual_page_for(command.name),
      arguments: arguments
    }
  end

  # The index of the first typed word that fails its argument's check, and
  # the check's description of what was expected — or nil if none fails.
  # Checking stops at a repeatable argument, since past one the positions no
  # longer line up with the form.
  def first_invalid_argument(command_name, arguments, typed_args, still_typing)
    typed_args.each_with_index do |word, i|
      arg = arguments[i]
      break if arg.nil?

      complete = !(still_typing && i == typed_args.size - 1)
      status, problem = EmpireCommands::ArgumentValidator.check(arg, word, complete:, command: command_name)
      return [ i, "\"#{word}\" is not #{problem}" ] if status == :bad
      break if arg[:repeatable]
    end
    nil
  end

  def manual_page_for(name)
    page = name.downcase
    page if File.exist?(Rails.root.join("app/views/manual/pages/#{page}.html.erb"))
  end
end
