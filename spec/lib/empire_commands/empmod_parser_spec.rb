# frozen_string_literal: true

require "rails_helper"

require_relative "../../../lib/empire_commands/empmod_parser"

RSpec.describe EmpireCommands::EmpmodParser do
  # Written for this spec, in the layout empmod.c uses.
  let(:source) do
    <<~'C'
      static int unrelated[] = { 1, 2 };
      struct cmndstr player_coms[] = {
          {"juggle <BALLS> [<HANDS>]", 2, c_juggle, C_MOD, NORM + CAP},
          {"whistle \"tune\" "
           "<NOTES>",
           0, c_whistle, 0, 0},
          {NULL, 0, NULL, 0, 0}
      };
      {"after <THE> <END>", 1, c_after, 0, GOD},
    C
  end

  it "reads each command's name, form, cost, modifier flag and permit bits, and stops at the list's end" do
    expect(described_class.new(source).parse).to eq([
      { name: "juggle", form: "juggle <BALLS> [<HANDS>]", cost: 2, c_modifier: true, permit_bits: [ :NORM, :CAP ] },
      { name: "whistle", form: 'whistle "tune" <NOTES>', cost: 0, c_modifier: false, permit_bits: [] }
    ])
  end

  it "fails on a permit bit it doesn't know, rather than showing a command to the wrong players" do
    expect { described_class.new(source.sub("NORM + CAP", "NORM + MAGIC")).parse }.to raise_error(KeyError, /MAGIC/)
  end
end
