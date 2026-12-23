require "rails_helper"

# Commands the app sends without the player typing them: pane reads, the
# keepalive and the play-page aids (D-58). Each command word written into the
# Rails or gateway code is listed here, sorted by whose session sends it, so a
# new one has to be classified before the suite passes.
RSpec.describe "Commands the app sends on its own" do
  # Sent on the player's own session, so Empire would charge that country.
  def player_session_commands = %w[version map bmap xdump starvation bestpath sstat]
  # Sent only on the deity session, which Empire never charges (`player->god`
  # in src/lib/player/dispatch.c).
  def deity_session_commands = %w[reload edit xdump]

  # The first word of each command string literal handed to the gateway's
  # session or to EmpireGateway.run_command.
  def command_words_in_source
    gateway = Rails.root.glob("gateway/lib/**/*.rb").flat_map do |path|
      path.read.scan(/(?:session\.run\(|grid\(session, |send_line\()"([a-z]+)/).flatten
    end
    rails = Rails.root.glob("{app,lib}/**/*.rb").flat_map do |path|
      path.read.scan(/run_command\((?:(?!run_command).)*?line: "([a-z]+)/m).flatten
    end
    (gateway + rails).uniq
  end

  def table_entry(word)
    EmpireCommands::CommandTable::ALL.find { |command| command.name == word }
  end

  # R-105
  describe "on a player's session" do
    it "classifies every command word the code sends" do
      known = player_session_commands | deity_session_commands

      expect(command_words_in_source).to include("starvation", "version", "xdump", "reload")
      expect(command_words_in_source - known).to be_empty
    end

    it "sends only commands that cost no BTUs" do
      player_session_commands.each do |word|
        entry = table_entry(word)
        expect(entry).not_to be_nil, "#{word} is not in Empire's command table"
        expect(entry.cost).to eq(0), "#{word} costs #{entry.cost} BTUs"
      end
    end
  end
end
