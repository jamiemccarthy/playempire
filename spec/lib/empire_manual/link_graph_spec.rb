require "rails_helper"

# R-63
RSpec.describe "Manual link graph" do
  pages_dir = Rails.root.join("app/views/manual/pages")

  pages = Dir.glob(pages_dir.join("*.html.erb")).sort.map do |path|
    name = File.basename(path, ".html.erb")
    content = File.read(path)
    next nil unless content =~ /\A---\n(.*?)\n---\n(.*)\z/m

    { name: name, front_matter: YAML.safe_load($1), body: $2 }
  end.compact

  page_names = pages.map { |p| p[:name] }.to_set

  it "has generated manual pages to verify" do
    expect(pages).not_to be_empty, "No generated manual pages found in #{pages_dir}"
  end

  # See-also links are checked in spec/requests/manual_spec.rb: many name a
  # subject, which has no page file of its own.
  it "has no broken body links" do
    broken = []

    pages.each do |page|
      page[:body].scan(/href="\/manual\/([^"]+)"/).flatten.uniq.each do |target|
        target_lower = target.downcase
        unless page_names.include?(target_lower)
          broken << "  #{page[:name]}: body link /manual/#{target} -> pages/#{target_lower}.html.erb (not found)"
        end
      end
    end

    expect(broken).to be_empty,
      "Broken body links found (#{broken.count}):\n#{broken.join("\n")}"
  end
end
