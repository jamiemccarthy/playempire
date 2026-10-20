# frozen_string_literal: true

require "rails_helper"

RSpec.describe EmpireCommands::PromptTranslator do
  def meaning(question, command: nil)
    described_class.translate(question, command: command)&.meaning
  end

  describe "the path prompt of move, test and explore" do
    it "says where the path so far ends and how much mobility is left" do
      translation = described_class.translate("<127.0: c 0,0> ", command: "move")

      expect(translation.meaning)
        .to eq("Moving: the path so far ends at 0,0 (capital), with 127.0 mobility left. Nothing moves until you finish.")
      expect(translation.hint).to include("h to finish here")
    end

    it "names the command from an abbreviation" do
      expect(meaning("<40.5: - 1,1> ", command: "expl")).to start_with("Exploring: the path so far ends at 1,1 (wilderness)")
      expect(meaning("<40.5: - 1,1> ", command: "test")).to start_with("Testing a move:")
    end

    it "falls back to plain moving when the command is unknown" do
      expect(meaning("<40.5: - 1,1> ")).to start_with("Moving:")
    end
  end

  it "says which kind of unit a navigate or march prompt is moving" do
    expect(meaning("<40.0:20.0: 3,1> ", command: "nav"))
      .to eq("Your ships are at 3,1, with between 20.0 and 40.0 mobility left.")
    expect(meaning("<30.0:30.0: 3,1> ", command: "march"))
      .to eq("Your land units are at 3,1, with 30.0 mobility left.")
  end

  it "translates the questions move asks when its arguments are left off" do
    expect(meaning("move what? ")).to eq("Which commodity?")
    expect(meaning("from sector : ")).to eq("Which sector should they leave from?")
    expect(meaning("Number of civilians to move? (max 990) ")).to eq("How many civilians? This sector has 990.")
  end

  it "translates the sector and unit selection prompts many commands share" do
    expect(meaning("(sects)? ")).to eq("Which sectors?")
    # snxtitem's own prompt names the table as ef_nameof prints it.
    expect(meaning("land(s)? ")).to eq("Which land units?")
    expect(meaning("nat(s)? ")).to eq("Which countries?")
  end

  it "words a question several commands share by the command that asked" do
    expect(meaning("Ship, land, or plane? ", command: "scu")).to start_with("What to scuttle")
    expect(meaning("Ship, land, or plane? ", command: "upgr")).to start_with("What to upgrade")
    expect(meaning("Amount: ", command: "work")).to start_with("How much mobility should each engineering unit")
    expect(meaning("Amount: ", command: "fort")).to start_with("How much mobility should each land unit spend fortifying")
  end

  it "keeps names with spaces whole where the prompt runs several together" do
    expect(meaning("2,0 light manufacturing iron ore threshold or direction or 'query'? "))
      .to start_with("Delivery from 2,0 (light manufacturing iron ore):")
  end

  it "counts the steps of a plane's flight path" do
    expect(meaning("<3: 2,0> ", command: "fly")).to eq("Flight path: 3 steps so far, ending over 2,0.")
  end

  it "names each land unit asked to join an attack" do
    expect(meaning("attack with cav  cavalry #3 in 2,0 (~ 100%) [ynYNq?] "))
      .to eq("Should cav  cavalry #3 (100% efficient, in no army) join the attack from 2,0?")
  end

  it "translates designate, threshold and distribute" do
    expect(meaning("1,1 0% wilderness  desig? ")).to eq("What should 1,1 (0% wilderness) become?")
    expect(meaning("0,0 capital  old threshold 50 new? "))
      .to eq("How much should 0,0 (capital) keep before distributing the rest? It is 50 now.")
    expect(meaning("Distribution sector? ")).to start_with("Which sector should these sectors distribute through")
  end

  it "translates build" do
    expect(meaning("Build (ship, nuke, bridge, plane, land unit, tower)? ")).to eq("What kind of thing to build?")
    expect(meaning("Ship type? ")).to eq("Which type of ship?")
    expect(meaning("Are you sure that you want to build 25 of them? ")).to eq("Really build 25 of them?")
  end

  it "translates load" do
    expect(meaning("What commodity (or 'plane' or 'land')? ", command: "unl"))
      .to eq("What to unload: a commodity, planes, or land units?")
    expect(meaning("Ship(s): ")).to eq("Which ships?")
    expect(meaning("Number of food to load onto cs cargo ship (#3) at 2,0? "))
      .to eq("How many food to load onto cs cargo ship (#3) at 2,0?")
  end

  it "translates the questions attack asks" do
    expect(meaning("Sector :  ")).to eq("Which sector to attack?")
    expect(meaning("Use plane support? ")).to eq("Should your planes support this attack?")
    expect(meaning("Number of mil from capital at 0,0 (max 45) : "))
      .to eq("How many military from capital at 0,0 join the attack?")
    expect(meaning("How many mil to move in from 0,0 (40 max)? "))
      .to eq("The sector is yours. How many military from 0,0 should move in?")
  end

  it "warns before a move would abandon a sector" do
    expect(meaning("Do you really want to abandon 2,0 [yn]? "))
      .to eq("This would leave 2,0 empty, and you would lose it. Go ahead?")
  end

  def choices(question, command: nil)
    described_class.translate(question, command: command).choices.map { |choice| [ choice.label, choice.text ] }
  end

  describe "question choices" do
    # R-103
    it "offers yes and no for the confirmations that go ahead only on y" do
      yes_no = [ [ "Yes", "y" ], [ "No", "n" ] ]

      expect(choices("Really scrap 2 ships [n]? ")).to eq(yes_no)
      expect(choices("Really scuttle 1 ship [n]? ")).to eq(yes_no)
      expect(choices("Are you sure that you want to build 25 of them? ")).to eq(yes_no)
      expect(choices("Are you sure you want to revert your bmap? ")).to eq(yes_no)
      expect(choices("Use fort support? ")).to eq(yes_no)
      expect(choices("New civilians on active reserve? (y/n) ")).to eq(yes_no)
    end

    # R-103
    it "offers yes and no for the question that asks again until it gets one" do
      expect(choices("Do you really want to abandon 3,1 [yn]? ")).to eq([ [ "Yes", "y" ], [ "No", "n" ] ])
    end

    # R-103
    it "offers the whole-army answers and quit when asked about a unit joining an attack" do
      question = "attack with Cavalry 3 in 2,2 (a 100%) [ynYNq?] "

      expect(choices(question).map(&:last)).to eq(%w[y n Y N q])
    end

    # R-103
    it "offers the answers a list question accepts, as the C code reads them" do
      expect(choices("alliance, friendly, neutrality, hostility, or war? ").map(&:last)).to eq(%w[a f n h w])
      expect(choices("pinpoint, or strategic? ").map(&:last)).to eq(%w[p s])
      expect(choices("Want update? [Yes|No|Check] ").map(&:last)).to eq(%w[y n c])
      expect(choices("Ship, land, or plane? ", command: "scrap").map(&:last)).to eq(%w[s l p])
      expect(choices("Ship, land, or plane? ", command: "upgrade").map(&:last)).to eq(%w[s l p])
      expect(choices("reject or accept? ").map(&:last)).to eq(%w[r a])
    end

    # R-103
    it "never offers an empty answer, for any question in the catalog" do
      offered = EmpireCommands::PromptCatalog.load.flat_map do |entry|
        entry.samples.flat_map do |sample|
          described_class.translate(sample, command: entry.translate_with)&.choices.to_a
        end
      end

      expect(offered).not_to be_empty
      expect(offered).to all(satisfy { |choice| choice.label.present? && choice.text.present? })
    end

    # R-103
    it "has none for a free-form question, translated or not" do
      expect(described_class.translate("Which lot to buy: ").choices).to eq([])
      expect(described_class.translate("<127.0: c 0,0> ", command: "move").choices).to eq([])
    end
  end

  it "returns nil for a question it has no rule for" do
    expect(described_class.translate("Country #: ")).to be_nil
  end
end
