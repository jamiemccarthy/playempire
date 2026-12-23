# frozen_string_literal: true

require "rails_helper"

RSpec.describe EmpireManual::Generator do
  around { |example| Dir.mktmpdir { |dir| @dir = Pathname(dir) and example.run } }

  def generate(sources, removals: [])
    @dir.join("info").mkpath
    @dir.join("pages").mkpath
    sources.each { |name, text| @dir.join("info", name).write(text) }
    @dir.join("removals.yml").write(removals.map { |pattern| { "pattern" => pattern } }.to_yaml)
    described_class.new(source_dir: @dir.join("info").to_s, output_dir: @dir.join("pages").to_s,
                        removals_path: @dir.join("removals.yml").to_s, commit: "abc", committed_at: "2026-01-02").call
  end

  def source(name, body) = ".TH Command #{name.upcase}\n.NA #{name} \"About #{name}\"\n.LV Basic\n#{body}\n.SA \"\"\n"

  it "writes a page for each source, linking only pages that exist, and removes pages whose source is gone" do
    @dir.join("pages").mkpath
    @dir.join("pages/old.html.erb").write("gone")

    expect(generate({ "hop.t" => source("hop", "See info skip and info jump."), "skip.t" => source("skip", "Text.") })).to eq(2)

    expect(@dir.join("pages").children.map { |path| path.basename.to_s }).to contain_exactly("hop.html.erb", "skip.html.erb", "LICENSE")
    hop = @dir.join("pages/hop.html.erb").read
    expect(YAML.safe_load(hop[/\A---\n(.*?)\n---\n/m, 1])).to include("name" => "hop", "upstream_commit" => "abc")
    expect(hop).to include('<a href="/manual/skip">info skip</a> and info jump')
  end

  it "leaves out the text the removals name" do
    generate({ "hop.t" => source("hop", "Keep this. Drop this.") }, removals: [ " Drop this\\." ])

    expect(@dir.join("pages/hop.html.erb").read).to include("<p>Keep this.</p>")
  end
end
