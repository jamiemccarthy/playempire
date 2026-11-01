require "rails_helper"

RSpec.describe "CommandHelp", type: :request do
  let(:user) { FactoryBot.create(:user) }
  let(:game) { FactoryBot.create(:game, name: "alpha", set_up_at: Time.current) }
  let!(:country) { FactoryBot.create(:country, game: game, user: user, number: 1, name: "Freedonia", broke_sanctuary_at: Time.current) }

  def sign_in
    post session_path, params: { email_address: user.email_address, password: "passwordnjR5ywKTD9IX" }
  end

  describe "GET /games/:game_name/command_help" do
    before { sign_in }

    # R-60
    it "returns the command and its arguments for a typed prefix" do
      get "/games/alpha/command_help", params: { input: "mov" }

      expect(response).to have_http_status(:ok)
      body = JSON.parse(response.body)
      expect(body["command"]).to eq("move")
      expect(body["arguments"].length).to be >= 3
      expect(body["arguments"].first["name"]).to eq("COMM")
    end

    # R-60
    it "marks the next argument as current once the last word is finished" do
      get "/games/alpha/command_help", params: { input: "move c 2,2 18 " }

      body = JSON.parse(response.body)
      # Four args: COMM, SECT, NUM, PATH|DESTINATION
      # Typed: move (command) c (COMM) 2,2 (SECT) 18 (NUM) — next is PATH|DESTINATION
      current = body["arguments"].find { |a| a["current"] }
      # PATH|DESTINATION is a choice; the parser names it after the first alternative
      expect(current["alternatives"]).to include("PATH", "DESTINATION")
    end

    # R-61
    it "reads a quoted country name with a space as one word, as Empire does" do
      # Split at the space, "Sylvania\"" would land on NUM and fail its check.
      get "/games/alpha/command_help", params: { input: %(offer loan "New Sylvania" 500 ) }

      arguments = JSON.parse(response.body)["arguments"]
      expect(arguments.none? { |a| a["invalid"] || a["blocked"] }).to be(true)
      expect(arguments.find { |a| a["name"] == "NAT" }["description"]).to include("double quotes")
      expect(arguments.find { |a| a["current"] }["name"]).to eq("DAYS")
    end

    # R-61
    it "keeps a quoted name current while its quote is open" do
      get "/games/alpha/command_help", params: { input: %(declare war "New ) }

      current = JSON.parse(response.body)["arguments"].find { |a| a["current"] }
      expect(current["name"]).to eq("NATS")
    end

    it "keeps the argument being typed current until a space follows it" do
      get "/games/alpha/command_help", params: { input: "move c 1" }

      body = JSON.parse(response.body)
      expect(body["arguments"].find { |a| a["current"] }["name"]).to eq("SECT")
      expect(body["arguments"].none? { |a| a["invalid"] }).to be(true)
    end

    # R-61
    describe "checking typed words against their arguments" do
      def arguments_for(input)
        get "/games/alpha/command_help", params: { input: input }
        JSON.parse(response.body)["arguments"].index_by { |a| a["name"] }
      end

      it "marks a number typed where the sector goes as invalid and blocks the rest" do
        args = arguments_for("move c 10 ")

        expect(args["SECT"]["invalid"]).to be(true)
        expect(args["SECT"]["problem"]).to eq('"10" is not a sector, like 0,0')
        expect(args["NUM"]["blocked"]).to be(true)
        expect(args["PATH"]["blocked"]).to be(true)
        expect(args["COMM"]["invalid"] || args["COMM"]["blocked"]).to be(false)
        expect(args.values.none? { |a| a["current"] }).to be(true)
      end

      it "flags the first bad word when the sector and number are swapped" do
        args = arguments_for("move c 10 0,0 nnh")

        expect(args["SECT"]["invalid"]).to be(true)
        expect(args["NUM"]["invalid"]).to be(false)
        expect(args["NUM"]["blocked"]).to be(true)
      end

      it "flags a finished word that cannot be a sector at all" do
        expect(arguments_for("move c 1,0 ")["SECT"]["invalid"]).to be(true)
      end

      it "leaves a correctly ordered command unflagged" do
        args = arguments_for("move c 0,0 10 u")

        expect(args.values.none? { |a| a["invalid"] || a["blocked"] }).to be(true)
        expect(args["PATH"]["current"]).to be(true)
      end

      it "accepts enlist's negative number, which sets a quota" do
        args = arguments_for("enlist 0,0:2,0 -400")

        expect(args["NUM"]["invalid"]).to be(false)
        expect(args["NUM"]["problem"]).to be_nil
      end
    end

    it "returns the manual page link when one exists" do
      get "/games/alpha/command_help", params: { input: "move" }

      body = JSON.parse(response.body)
      expect(body["manual_page"]).to eq("move")
    end

    it "includes glossary descriptions for known placeholders" do
      get "/games/alpha/command_help", params: { input: "move" }

      body = JSON.parse(response.body)
      comm = body["arguments"].find { |a| a["name"] == "COMM" }
      expect(comm["description"]).to be_present
    end

    it "describes explore's first argument as the people who go" do
      get "/games/alpha/command_help", params: { input: "explore" }

      first = JSON.parse(response.body)["arguments"].first
      expect(first["alternatives"]).to eq(%w[c m])
      expect(first["description"]).to include("c civilians", "m military")
    end

    it "returns empty JSON for empty input" do
      get "/games/alpha/command_help", params: { input: "" }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)).to eq({})
    end

    it "returns no match for an unknown prefix" do
      get "/games/alpha/command_help", params: { input: "zzz" }

      body = JSON.parse(response.body)
      expect(body["error"]).to eq("no match")
    end

    # R-58
    it "resolves x to xdump" do
      get "/games/alpha/command_help", params: { input: "x" }

      body = JSON.parse(response.body)
      expect(body["command"]).to eq("xdump")
    end

    # R-58
    it "does not suggest deity commands to players" do
      get "/games/alpha/command_help", params: { input: "add" }

      body = JSON.parse(response.body)
      # "add" has GOD permit, so it's invisible to a player
      expect(body["error"]).to eq("no match")
    end

    it "handles a command with no arguments" do
      get "/games/alpha/command_help", params: { input: "version" }

      body = JSON.parse(response.body)
      expect(body["command"]).to eq("version")
      expect(body["arguments"]).to eq([])
    end

    it "handles optional arguments" do
      get "/games/alpha/command_help", params: { input: "accept" }

      body = JSON.parse(response.body)
      expect(body["command"]).to eq("accept")
      optional = body["arguments"].select { |a| a["optional"] }
      expect(optional).not_to be_empty
    end

    it "handles repeatable arguments" do
      get "/games/alpha/command_help", params: { input: "telegram" }

      body = JSON.parse(response.body)
      repeatable = body["arguments"].select { |a| a["repeatable"] }
      expect(repeatable).not_to be_empty
    end
  end

  # R-60
  describe "info/help manual lookup" do
    before { sign_in }

    it "returns the manual page for info <topic>" do
      get "/games/alpha/command_help", params: { input: "info move" }

      body = JSON.parse(response.body)
      expect(body["info"]).to be(true)
      expect(body["manual_page"]["name"]).to eq("move")
      expect(body["manual_page"]["body"]).to be_present
    end

    it "returns the manual page for help <topic>" do
      get "/games/alpha/command_help", params: { input: "help move" }

      body = JSON.parse(response.body)
      expect(body["info"]).to be(true)
      expect(body["manual_page"]["name"]).to eq("move")
    end

    it "includes the overlay when one exists" do
      get "/games/alpha/command_help", params: { input: "info break" }

      body = JSON.parse(response.body)
      expect(body["manual_page"]["overlay"]).to be_present
    end

    it "returns not_found for a topic with no page" do
      get "/games/alpha/command_help", params: { input: "info nonexistent" }

      body = JSON.parse(response.body)
      expect(body["info"]).to be(true)
      expect(body["not_found"]).to eq("nonexistent")
    end

    it "returns a prompt when info has no topic" do
      get "/games/alpha/command_help", params: { input: "info" }

      body = JSON.parse(response.body)
      expect(body["info"]).to be(true)
      expect(body["message"]).to be_present
    end
  end

  describe "never contacting Empire" do
    before { sign_in }

    # Every public gateway method is replaced by one that fails the example if
    # called, and no HTTP connection may be opened at all.
    def forbid_gateway_calls
      EmpireGateway.singleton_class.public_instance_methods(false).each do |name|
        allow(EmpireGateway).to receive(name) { raise "EmpireGateway.#{name} was called" }
      end
      allow(Net::HTTP).to receive(:new) { raise "an HTTP connection was opened" }
    end

    # R-60
    it "makes no gateway call for an ordinary command line" do
      forbid_gateway_calls

      get "/games/alpha/command_help", params: { input: "move c 2,2 " }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["command"]).to eq("move")
    end

    # R-60
    it "makes no gateway call for an info line" do
      forbid_gateway_calls

      get "/games/alpha/command_help", params: { input: "info move" }

      expect(response).to have_http_status(:ok)
      expect(JSON.parse(response.body)["manual_page"]["name"]).to eq("move")
    end
  end
end
