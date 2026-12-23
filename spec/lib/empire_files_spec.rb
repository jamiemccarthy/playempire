# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("game_containers/lib/game_containers").to_s

RSpec.describe EmpireFiles do
  def commit = GameContainers::Docker::PRODUCTION_IMAGE[/:sha-(\h{40})\z/, 1]

  # R-174
  it "makes only files git ignores, so none of Empire's text is in this repository" do
    ignored = Rails.root.join(".gitignore").read.lines(chomp: true).map { |line| line.delete_suffix("/") }

    expect(ignored).to include(*described_class::PATHS.values.map { |path| "/#{path}" })
  end

  # R-174
  it "made them from the commit the server image the app deploys is built from" do
    json = described_class::PATHS.values_at(:command_table, :prompt_questions)
      .map { |path| JSON.parse(Rails.root.join(path).read).fetch("commit") }
    pages = Rails.root.glob("#{described_class::PATHS[:manual]}/*.html.erb")
      .map { |path| path.read[/^upstream_commit: (\h+)$/, 1] }

    expect((json + pages).uniq).to eq([ commit ]), "run `bin/rails empire_files:generate`"
  end

  describe EmpireFiles::ShipTypes do
    # Made up, in the layout of Empire's ship.config.
    let(:config) do
      <<~TEXT
        # A notice.
        type name        cost
         3  "ra   raft"     10
         4  "ga   galleon"  20
        40  "ca   canoe"     5
        type speed
         3  "ra   raft"      1
         4  "ga   galleon"   2
        40  "ca   canoe"     3
        type flags
         3  "ra   raft"      ()
         4  "ga   galleon"   ()
        40  "ca   canoe"     ()
      TEXT
    end

    # R-140
    it "leaves out every line of the one type, and changes no other line" do
      made = described_class.from(config)

      expect(made).to end_with(config.lines.grep_v(/galleon/).join)
      expect(made).not_to include("galleon")
      expect(made.delete_suffix(config.lines.grep_v(/galleon/).join).lines).to all(start_with("#"))
    end

    # R-140
    it "stops if the type isn't defined the way it expects" do
      expect { described_class.from(config.sub(/^ 4.*\n/, "")) }.to raise_error(EmpireFiles::Error, /found 2/)
    end
  end
end
