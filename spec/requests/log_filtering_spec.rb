require "rails_helper"

RSpec.describe "Log parameter filtering" do
  # ──────────────────────────────────────────────────────────────────────────
  # Layer 1: filter_parameters config inclusion.
  # ──────────────────────────────────────────────────────────────────────────
  describe "Rails.application.config.filter_parameters" do
    # Rails compiles the symbol array into a combined Regexp after the first
    # logged request and writes the compiled form back into the config. Specs
    # that hard-code `expect(fp).to include(:secret_token)` pass when the
    # compile hasn't happened yet and fail after — depending on test order.
    # Normalize both forms so these assertions are order-independent.
    def covered_tokens
      Rails.application.config.filter_parameters.flat_map do |f|
        case f
        when Symbol then [ f ]
        when Regexp then f.source.scan(/\(\?i:([^)]+)\)/).flatten.map(&:to_sym)
        end
      end
    end

    it "includes :secret_token" do
      expect(covered_tokens).to include(:secret_token)
    end

    it "includes :passw (this project's catch-all for password and password_confirmation)" do
      expect(covered_tokens).to include(:passw)
    end

    it "includes :email" do
      expect(covered_tokens).to include(:email)
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Layer 2: ActiveSupport::ParameterFilter behavior.
  # ──────────────────────────────────────────────────────────────────────────
  describe "ActionDispatch parameter filter behavior" do
    let(:filter) { ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters) }

    it "redacts secret_token" do
      expect(filter.filter("secret_token" => "abc123"))
        .to eq("secret_token" => "[FILTERED]")
    end

    it "redacts password" do
      expect(filter.filter("password" => "hunter2"))
        .to eq("password" => "[FILTERED]")
    end

    it "redacts password_confirmation" do
      expect(filter.filter("password_confirmation" => "hunter2"))
        .to eq("password_confirmation" => "[FILTERED]")
    end

    it "redacts email_address" do
      expect(filter.filter("email_address" => "someone@example.com"))
        .to eq("email_address" => "[FILTERED]")
    end

    it "does not redact unrelated params" do
      expect(filter.filter("display_name" => "Jane"))
        .to eq("display_name" => "Jane")
    end
  end

  # ──────────────────────────────────────────────────────────────────────────
  # Layer 3: end-to-end log capture under SemanticLogger.
  # ──────────────────────────────────────────────────────────────────────────
  describe "secret_token is scrubbed from request log lines", type: :request do
    let(:log_output) { StringIO.new }
    let(:appender)   { SemanticLogger.add_appender(io: log_output, formatter: :json) }

    before { appender }
    after  { SemanticLogger.remove_appender(appender) }

    it "filters secret_token from GET /signup/verify log" do
      get "/signup/verify", params: { secret_token: "PLAINTEXT-VERIFY-TOKEN" }
      SemanticLogger.flush
      logged = log_output.string
      expect(logged).to include("[FILTERED]")
      expect(logged).not_to include("PLAINTEXT-VERIFY-TOKEN")
    end

    it "filters secret_token from GET /password_reset/edit log" do
      get "/password_reset/edit", params: { secret_token: "PLAINTEXT-RESET-TOKEN" }
      SemanticLogger.flush
      logged = log_output.string
      expect(logged).to include("[FILTERED]")
      expect(logged).not_to include("PLAINTEXT-RESET-TOKEN")
    end
  end
end
