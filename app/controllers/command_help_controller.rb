# Serves command help: the manual page for `info <topic>` and `help <topic>`,
# and, for any other line, what EmpireCommands::CommandHelp works out from it.
#
# The play page works out a command line's help in the browser
# (command_line_help.js), from the catalog this app renders into the page, so
# it asks here only for a manual page. The answer for any other line stays
# here so the two can be compared, and for a page loaded before that change.
# This endpoint never touches the Empire server.
class CommandHelpController < ApplicationController
  before_action :set_game_and_country

  MANUAL_PAGE_DIR = Rails.root.join("app/views/manual/pages")
  MANUAL_OVERLAY_DIR = Rails.root.join("app/views/manual/overlays")

  # GET /games/:game_name/command_help?input=mov
  def show
    input = params[:input].to_s
    word = input.strip.split(/\s+/).first.to_s.downcase
    if word == "info" || word == "help"
      render json: manual_lookup(input.strip) and return
    end

    render json: EmpireCommands::CommandHelp.payload(
      input, catalog: CommandHelpCatalog.current, sanctuary: !@country.broke_sanctuary?
    )
  end

  private

  def set_game_and_country
    @game = Game.find_by!(name: params[:game_name])
    @country = @game.country_for(current_user)

    return if @country

    redirect_without_country(@game)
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
end
