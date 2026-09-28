class ManualController < ApplicationController
  allow_unauthenticated_access

  PAGE_DIR = Rails.root.join("app/views/manual/pages")
  OVERLAY_DIR = Rails.root.join("app/views/manual/overlays")
  CLASSES = %w[Command Concept Introduction Server].freeze

  # Empire's subject pages: an index of every page whose see-also line names
  # the subject. Empire's build generates them (info/mksubj.pl, with this list
  # from info/subjects.mk), so they have no .t source for manual:generate to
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
    @pages = filter_pages(@pages) if params[:q].present?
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

    @page = YAML.safe_load($1)
    @body_html = $2.sub(/\A<!-- .*? -->\n/, "")

    overlay_path = OVERLAY_DIR.join("#{name}.html.erb")
    @overlay_html = if overlay_path.exist?
      render_to_string(file: overlay_path.to_s, layout: false)
    end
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

      YAML.safe_load($1)
    end
  end

  def filter_pages(pages)
    query = params[:q].downcase
    pages.select do |page|
      page["name"].to_s.downcase.include?(query) ||
        page["summary"].to_s.downcase.include?(query)
    end
  end
end
