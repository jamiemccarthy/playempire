require "rails_helper"

# config/empire/ship_types replaces Empire's whole ship table in every new
# game (D-84). spec/fixtures/empserver/ship.config is a copy of Empire's, from
# empserver-docker's src/lib/global/ship.config; copy it again when the game
# image takes a new version of Empire.
#
# R-140
RSpec.describe "the game's ship types", type: :config do
  # Empire's number for the type Playempire leaves out.
  left_out = 4

  # The lines that define something: comments and the space that only lines up
  # columns don't count.
  def definitions(path)
    Rails.root.join(path).readlines(chomp: true)
      .map { |line| line.sub(/#.*/, "").squish }.reject(&:empty?)
  end

  let(:ours) { definitions("config/empire/ship_types") }
  let(:empires) { definitions("spec/fixtures/empserver/ship.config") }

  it "are Empire's, in every detail, without the one type left out" do
    kept, removed = empires.partition { |line| !line.start_with?("#{left_out} ") }

    expect(removed.size).to eq(3)
    expect(ours).to eq(kept)
  end

  it "name the type left out nowhere, comments included" do
    code, name = empires.grep(/\A#{left_out} /).first[/"([^"]+)"/, 1].split(" ", 2)
    text = Rails.root.join("config/empire/ship_types").read

    expect(text).not_to match(/#{name}/i)
    expect(text).not_to match(/"#{code} /)
  end
end
