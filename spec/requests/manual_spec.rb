require "rails_helper"

RSpec.describe "Manual", type: :request do
  before do
    # Ensure generated pages exist for the index/show specs. The rake task
    # may not have been run in CI, so generate a minimal set if the directory
    # is empty.
    ensure_manual_pages_exist
  end

  describe "GET /manual" do
    it "renders successfully" do
      get manual_path
      expect(response).to have_http_status(:ok)
    end

    it "shows page names" do
      get manual_path
      expect(response.body).to include("move")
      expect(response.body).to include("attack")
    end

    it "groups pages by class" do
      get manual_path
      expect(response.body).to include("Commands")
      expect(response.body).to include("Concepts")
    end

    it "excludes obsolete pages from the index" do
      get manual_path
      # 'level' is a page marked Obsolete in the real source.
      # It should not appear in the index listing.
      obsolete_names = manual_page_names.select { |n| manual_page_level(n) == "Obsolete" }
      skip "no obsolete pages in generated output" if obsolete_names.empty?

      obsolete_names.each do |name|
        expect(response.body).not_to include(%(href="/manual/#{name}"))
      end
    end

    it "filters by name when q is provided" do
      get manual_path, params: { q: "move" }
      expect(response.body).to include("move")
      expect(response.body).not_to include("attack")
    end

    it "works without authentication" do
      get manual_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "GET /manual/:name" do
    # R-140
    it "leaves the ship type the games don't have out of every page" do
      pages = Rails.root.glob("app/views/manual/{pages,overlays}/*.html.erb")

      expect(pages.size).to be > 200
      expect(pages.select { |page| page.read.match?(/slave ship/i) }).to be_empty
    end

    # R-173
    it "ends each page and subject page with Empire's copyright and license, and a link to the credits" do
      %w[move syntax transportation].each do |name|
        get manual_page_path(name)

        notice = Capybara.string(response.body).find(".pe-manual__license")
        expect(notice).to have_text(/copyright © 1986–2021 Dave Pare,.*Markus Armbruster/, normalize_ws: true), name
        expect(notice).to have_text(/changed for this site by James R. McCarthy in \d{4}/, normalize_ws: true), name
        expect(notice).to have_link("GNU General Public License", href: "/gpl-3.0.txt")
        expect(notice).to have_link("Credits and history", href: credits_path)
      end
      expect(Rails.public_path.join("gpl-3.0.txt").read).to include("GNU GENERAL PUBLIC LICENSE", "Version 3, 29 June 2007")
    end

    it "renders a page" do
      get manual_page_path("move")
      expect(response).to have_http_status(:ok)
    end

    it "shows the page title and body" do
      get manual_page_path("move")
      expect(response.body).to include("MOVE")
      expect(response.body).to include("move command")
    end

    it "renders the player guide as HTML, not as escaped text" do
      get manual_page_path("census")

      guide = Capybara.string(response.body).find(".pe-manual__overlay")
      expect(guide).to have_css("code", text: "-3:3,-3:3")
      expect(response.body).not_to include("&lt;code&gt;")
    end

    it "shows the synopsis" do
      get manual_page_path("move")
      expect(response.body).to include("move")
      expect(response.body).to include("ITEM")
    end

    it "shows see-also links" do
      get manual_page_path("move")
      expect(response.body).to include("See also")
      expect(response.body).to include("navigate")
    end

    it "returns 404 for a non-existent page" do
      get manual_page_path("nonexistent_page_xyz")
      expect(response).to have_http_status(:not_found)
    end

    it "works without authentication" do
      get manual_page_path("move")
      expect(response).to have_http_status(:ok)
    end

    # Empire's see-also lines name both pages and subjects; a subject has no
    # page file of its own, so the controller builds it.
    it "resolves every see-also link to a page or a subject" do
      targets = manual_page_names.flat_map { |name| Array(manual_page_meta(name)&.dig("see_also")) }.uniq

      broken = targets.reject do |topic|
        get manual_page_path(topic.downcase)
        response.ok?
      end
      expect(broken).to be_empty
    end

    it "renders a subject page listing the pages that name the subject" do
      get manual_page_path("transportation")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("<h1>Transportation</h1>", %(href="/manual/move"))
      expect(response.body).not_to include(%(href="/manual/attack"))
    end

    it "lists the subjects on the index" do
      get manual_path
      expect(response.body).to include(%(href="/manual/landunits"))
    end

    # R-119
    it "links Sector-types and Syntax above the subjects, not in Concepts" do
      get manual_path
      html = Capybara.string(response.body)

      expect(html.all(".pe-manual__front a").map(&:text)).to eq(%w[Sector-types Syntax])
      concepts = html.find(".pe-manual__chapter--concept")
      expect(concepts).to have_no_link("Sector-types")
      expect(concepts).to have_no_link("Syntax")
      expect(response.body.index("pe-manual__front")).to be < response.body.index(">Subjects<")
    end

    # R-119
    it "lists Introductions, then Subjects, then Concepts and Commands" do
      get manual_path
      headings = Capybara.string(response.body).all("h2.pe-manual__class-title").map(&:text)

      expect(headings.first(4)).to eq(%w[Introductions Subjects Concepts Commands])
    end

    # R-119
    it "still finds Syntax under Concepts in a search" do
      get manual_path, params: { q: "syntax" }

      expect(Capybara.string(response.body).find(".pe-manual__chapter--concept")).to have_link("Syntax")
      expect(response.body).not_to include("pe-manual__front")
    end

    # R-119
    it "says how many matches Expert hides when a search matches only those" do
      get manual_path, params: { q: "technology" }
      html = Capybara.string(response.body)

      expect(html.find(".pe-manual__expert-matches").text.squish).to eq("1 Expert page matches. Show Expert pages")
      expect(html).to have_css(".pe-manual__entry--expert", text: "Technology")
    end

    # R-119
    it "counts the matches Expert hides, Server pages among them, as more besides the ones shown" do
      get manual_path, params: { q: "ship" }
      html = Capybara.string(response.body)
      hidden = html.all(".pe-manual__entry--expert, .pe-manual__chapter--server .pe-manual__entry").size

      expect(hidden).to be_between(1, html.all(".pe-manual__entry").size - 1)
      expect(html.find(".pe-manual__expert-matches").text.squish).to start_with("#{hidden} more Expert pages match.")
    end

    # R-119
    it "says nothing about Expert when the search matches no Expert pages" do
      get manual_path, params: { q: "fire" }

      expect(Capybara.string(response.body)).to have_css(".pe-manual__entry").and have_no_css(".pe-manual__expert-matches")
    end

    # R-119
    it "marks Expert pages, Kill among them, for the Expert checkbox" do
      get manual_path
      html = Capybara.string(response.body)

      expect(html).to have_css(".pe-manual__entry--expert", text: "Kill")
      expect(html).to have_css(".pe-manual__entry:not(.pe-manual__entry--expert)", text: "move")
      expect(html).to have_unchecked_field("Expert")
      get manual_page_path("kill")
      expect(response.body).to include("Expert")
    end

    it "renders an obsolete page (not excluded from show)" do
      obsolete_names = manual_page_names.select { |n| manual_page_level(n) == "Obsolete" }
      skip "no obsolete pages in generated output" if obsolete_names.empty?

      get manual_page_path(obsolete_names.first.downcase)
      expect(response).to have_http_status(:ok)
    end
  end

  private

  def manual_pages_dir
    Rails.root.join("app/views/manual/pages")
  end

  def manual_page_names
    Dir.glob(manual_pages_dir.join("*.html.erb")).map do |path|
      File.basename(path, ".html.erb")
    end
  end

  def manual_page_level(name)
    manual_page_meta(name)&.dig("level")
  end

  def manual_page_meta(name)
    path = manual_pages_dir.join("#{name}.html.erb")
    return nil unless path.exist?

    content = path.read
    return nil unless content =~ /\A---\n(.*?)\n---\n/m

    YAML.safe_load($1)
  end

  # If the generated pages don't exist (e.g. CI without the empserver source),
  # write a few minimal stubs so the specs can exercise the controller.
  def ensure_manual_pages_exist
    return if manual_page_names.any?

    dir = manual_pages_dir
    FileUtils.mkdir_p(dir)

    stubs = {
      "move" => {
        "name" => "move", "klass" => "Command", "title" => "MOVE",
        "level" => "Basic", "summary" => "Transport ore, civilians, guns, etc",
        "synopsis" => "move <ITEM> <SECT> <NUMBER> <ROUTE|DESTINATION>",
        "see_also" => %w[navigate transport test explore],
        "upstream_commit" => "test", "generated_at" => "test"
      },
      "attack" => {
        "name" => "attack", "klass" => "Command", "title" => "ATTACK",
        "level" => "Basic", "summary" => "Sector vs. sector combat",
        "synopsis" => "attack <SECT>",
        "see_also" => %w[Attacking Combat],
        "upstream_commit" => "test", "generated_at" => "test"
      },
      "syntax" => {
        "name" => "Syntax", "klass" => "Concept", "title" => "Command Syntax",
        "level" => "Basic", "summary" => "The Empire command syntax",
        "synopsis" => nil,
        "see_also" => %w[realm Selector],
        "upstream_commit" => "test", "generated_at" => "test"
      },
      "level" => {
        "name" => "level", "klass" => "Command", "title" => "LEVEL",
        "level" => "Obsolete", "summary" => "An obsolete command",
        "synopsis" => nil,
        "see_also" => [],
        "upstream_commit" => "test", "generated_at" => "test"
      }
    }

    stubs.each do |name, meta|
      yaml = YAML.dump(meta)
      body = case name
      when "move"
               "<p>The move command is crucial to Empire.</p>"
      when "attack"
               "<p>The attack command attacks a sector.</p>"
      else
               "<p>Body text.</p>"
      end
      File.write(dir.join("#{name}.html.erb"), "#{yaml}---\n#{body}\n")
    end
  end
end
