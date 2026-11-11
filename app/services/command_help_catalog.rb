# The catalog EmpireCommands::CommandHelp builds, with this app's manual pages,
# built once per process: the command table and manual pages only change with
# a deploy. The play page renders it for command_line_help.js.
module CommandHelpCatalog
  MANUAL_PAGE_DIR = Rails.root.join("app/views/manual/pages")

  def self.current
    @current ||= EmpireCommands::CommandHelp.catalog(manual_pages: manual_pages)
  end

  # The same, as the JSON the page carries.
  def self.json
    @json ||= current.to_json
  end

  def self.manual_pages
    Dir.children(MANUAL_PAGE_DIR).filter_map do |file|
      file.delete_suffix(".html.erb") if file.end_with?(".html.erb")
    end.to_set
  end
  private_class_method :manual_pages
end
