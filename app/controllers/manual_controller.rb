class ManualController < ApplicationController
  allow_unauthenticated_access

  PAGE_DIR = Rails.root.join("app/views/manual/pages")
  # The hand-written player guides, by topic name. Looked up here rather than
  # by building a path from the request, so only these files can be read.
  OVERLAYS = Rails.root.glob("app/views/manual/overlays/*.html.erb")
    .to_h { |path| [ path.basename(".html.erb").to_s, path ] }.freeze
  # The chapters in the order the index lists them, a new player's first.
  CLASSES = %w[Introduction Concept Command Server].freeze

  # Pages the front page links on their own, above the subjects, instead of
  # in their chapter: the ones a new player needs first.
  FRONT_PAGES = %w[Sector-types Syntax].freeze

  # Levels set here rather than by Empire's source. Kill is about killing your
  # own connection, not anything in the game, so it isn't one for a new player.
  LEVEL_OVERRIDES = { "Kill" => "Expert" }.freeze

  # Empire's subject pages: an index of every page whose see-also line names
  # the subject. Empire's build generates them (info/mksubj.pl, with this list
  # from info/subjects.mk), so they have no .t source for empire_files:generate to
  # convert; they are built here from the generated pages' see_also lists.
  SUBJECTS = %w[
    Combat Commerce Commodities Communication Deity Detection Diplomacy
    Distribution Introduction LandUnits Loans Maps Nations Nukes Occupation
    Planes Playing Populace Producing Sectors Server Ships Transportation Updates
  ].freeze

  def index
    @subjects = SUBJECTS
    @pages = load_all_pages
    @pages = @pages.reject { |p| p["level"] == "Obsolete" }
    if params[:q].present?
      @pages = filter_pages(@pages)
      @expert_matches = @pages.count { |page| expert_only?(page) }
    end
    if params[:q].blank?
      @front_pages, @pages = @pages.partition { |page| FRONT_PAGES.include?(page["name"]) }
    end
    @pages_by_class = @pages.group_by { |p| p["klass"] }
  end

  def show
    name = params[:name].to_s.downcase.gsub(/[^a-z0-9_-]/, "")
    raise ActionController::RoutingError, "Not Found" if name.empty?

    path = PAGE_DIR.join("#{name}.html.erb")
    return show_subject(name) unless path.exist?

    content = path.read
    unless content =~ /\A---\n(.*?)\n---\n(.*)\z/m
      raise ActionController::RoutingError, "Not Found"
    end

    @page = with_level_override(YAML.safe_load($1))
    @body_html = $2.sub(/\A<!-- .*? -->\n/, "")

    @overlay_html = OVERLAYS[name]&.read
  end

  private

  def show_subject(name)
    @subject = SUBJECTS.find { |subject| subject.downcase == name }
    raise ActionController::RoutingError, "Not Found" unless @subject

    pages = load_all_pages.select { |page| Array(page["see_also"]).include?(@subject) }
    @pages_by_class = pages.reject { |page| page["level"] == "Obsolete" }.group_by { |page| page["klass"] }
    render :subject
  end

  def load_all_pages
    files = Dir.glob(PAGE_DIR.join("*.html.erb")).sort
    files.filter_map do |path|
      content = File.read(path)
      next unless content =~ /\A---\n(.*?)\n---\n/m

      with_level_override(YAML.safe_load($1))
    end
  end

  def with_level_override(page)
    level = LEVEL_OVERRIDES[page["name"]]
    level ? page.merge("level" => level) : page
  end

  # Pages the manual lists only with Expert ticked: those Empire marks Expert,
  # and the whole Server chapter (the .pe-manual__lists rules).
  def expert_only?(page)
    page["level"] == "Expert" || page["klass"] == "Server"
  end

  def filter_pages(pages)
    query = params[:q].downcase
    pages.select do |page|
      page["name"].to_s.downcase.include?(query) ||
        page["summary"].to_s.downcase.include?(query)
    end
  end
end
