require "rails_helper"

RSpec.describe "Internal::EmpireOutputs sanctuary hint", type: :request do
  include ActionCable::TestHelper

  let(:secret) { "shared-gateway-secret" }
  let(:country_name) { "Freedonia" }
  let(:path) { "/internal/games/alpha/countries/#{country_name}/output" }
  let(:stream) { EmpireOutputBroadcast.stream_name(game: "alpha", country: country_name) }
  let!(:game) { FactoryBot.create(:game, name: "alpha") }
  let!(:country) { FactoryBot.create(:country, game: game, name: country_name) }

  before do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("EMPIRE_GATEWAY_SECRET").and_return(secret)
  end

  def reply_to(command, line: nil)
    line ||= %("#{command.split.first}" is not a legal command)
    output = {
      kind: "batch",
      lines: [ { kind: "data", runs: [ { text: line, highlight: false } ] },
               { kind: "data", runs: [ { text: 'Try "list of commands" or "info"', highlight: false } ] } ],
      journal: { sequence: 1, command: command, issued_at: "2026-09-23T12:00:00Z" }
    }
    post path, params: { output: output }, as: :json, headers: { "Authorization" => "Bearer #{secret}" }
    expect(response).to have_http_status(:no_content)
  end

  def messages = broadcasts(stream).map { |m| ActiveSupport::JSON.decode(m) }

  # R-111
  describe "Empire's unknown-command reply to a word an active country could use" do
    it "passes Empire's lines through and adds no line of the app's own to the transcript or scrollback" do
      reply_to("map")

      expect(messages.grep(/not a legal command/).size).to eq(1)
      expect(messages.join).not_to include("leave sanctuary")
      expect(country.reload.scrollback.full_text).not_to include("leave sanctuary")
    end
  end
end
