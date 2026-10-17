require "logger"
require_relative "../../gateway/lib/empire"
require_relative "support/scripted_connection"

RSpec.describe Empire::EndpointResolver do
  let(:logger) { Logger.new(IO::NULL) }
  let(:rails_client) { instance_double(Empire::RailsClient) }

  subject(:resolver) { described_class.new(rails_client: rails_client, logger: logger) }

  describe "#resolve" do
    # R-12
    it "asks Rails for the connection details" do
      allow(rails_client).to receive(:fetch_connection)
        .with(game: "alpha")
        .and_return({ "host" => "empire-alpha", "port" => 6665, "deity_password" => "secret" })

      details = resolver.resolve("alpha")

      expect(details.host).to eq("empire-alpha")
      expect(details.port).to eq(6665)
      expect(details.deity_password).to eq("secret")
    end

    # R-12
    it "caches the result so it does not ask Rails twice" do
      allow(rails_client).to receive(:fetch_connection)
        .with(game: "alpha")
        .and_return({ "host" => "empire-alpha", "port" => 6665, "deity_password" => "secret" })

      resolver.resolve("alpha")
      resolver.resolve("alpha")

      expect(rails_client).to have_received(:fetch_connection).once
    end

    # R-12
    it "caches different games separately" do
      allow(rails_client).to receive(:fetch_connection).with(game: "alpha")
        .and_return({ "host" => "alpha-host", "port" => 6665, "deity_password" => "a" })
      allow(rails_client).to receive(:fetch_connection).with(game: "beta")
        .and_return({ "host" => "beta-host", "port" => 6666, "deity_password" => "b" })

      alpha = resolver.resolve("alpha")
      beta = resolver.resolve("beta")

      expect(alpha.host).to eq("alpha-host")
      expect(beta.host).to eq("beta-host")
    end

    it "returns nil when Rails has no game by that name" do
      allow(rails_client).to receive(:fetch_connection).with(game: "unknown").and_return(nil)

      expect(resolver.resolve("unknown")).to be_nil
    end

    it "returns nil when Rails is unreachable" do
      allow(rails_client).to receive(:fetch_connection).with(game: "alpha").and_raise(StandardError)

      expect(resolver.resolve("alpha")).to be_nil
    end
  end

  # R-12
  describe "#drop" do
    it "drops the cached entry so the next resolve re-fetches" do
      allow(rails_client).to receive(:fetch_connection)
        .with(game: "alpha")
        .and_return({ "host" => "alpha-host", "port" => 6665, "deity_password" => "s" })

      resolver.resolve("alpha")
      resolver.drop("alpha")
      resolver.resolve("alpha")

      expect(rails_client).to have_received(:fetch_connection).twice
    end

    it "does nothing for a game that was never resolved" do
      expect { resolver.drop("never") }.not_to raise_error
    end
  end
end
