require "logger"
require "stringio"
require "webmock/rspec"
require_relative "../../gateway/lib/empire"

RSpec.describe Empire::RailsClient do
  let(:log) { StringIO.new }
  let(:client) { described_class.new(base_url: "http://rails.test", secret: "s", logger: Logger.new(log)) }
  let(:url) { "http://rails.test/internal/games/alpha/connection" }

  describe "#fetch_connection" do
    it "returns the parsed details" do
      WebMock.stub_request(:get, url).to_return(status: 200, body: { host: "empire-alpha", port: 6665 }.to_json)

      expect(client.fetch_connection(game: "alpha")).to eq("host" => "empire-alpha", "port" => 6665)
    end

    it "returns nil for a game Rails does not know" do
      WebMock.stub_request(:get, url).to_return(status: 404)

      expect(client.fetch_connection(game: "alpha")).to be_nil
    end

    it "logs the error Rails gives with a refusal, and raises" do
      WebMock.stub_request(:get, url).to_return(status: 503, body: { error: "game alpha has no empire_host" }.to_json)

      expect { client.fetch_connection(game: "alpha") }.to raise_error(RuntimeError, /503/)
      expect(log.string).to include("Rails returned 503 for /internal/games/alpha/connection: game alpha has no empire_host")
    end

    it "logs just the status when the refusal has no JSON error" do
      WebMock.stub_request(:get, url).to_return(status: 500, body: "<html>oops</html>")

      expect { client.fetch_connection(game: "alpha") }.to raise_error(RuntimeError, /500/)
      expect(log.string).to include("Rails returned 500 for /internal/games/alpha/connection\n")
    end
  end
end
