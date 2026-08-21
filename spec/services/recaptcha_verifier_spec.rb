require "rails_helper"

RSpec.describe RecaptchaVerifier do
  around do |example|
    original = Rails.application.config.x.enable_recaptcha
    example.run
  ensure
    Rails.application.config.x.enable_recaptcha = original.is_a?(ActiveSupport::OrderedOptions) ? nil : original
  end

  describe "flag off" do
    before { Rails.application.config.x.enable_recaptcha = false }

    it "returns true without a network call, regardless of token" do
      expect(Recaptcha).not_to receive(:verify_via_api_call)
      expect(described_class.verify(nil, action: "signup", request: instance_double(ActionDispatch::Request))).to be true
    end
  end

  describe "flag on" do
    before { Rails.application.config.x.enable_recaptcha = true }

    let(:request) { instance_double(ActionDispatch::Request, remote_ip: "1.2.3.4") }

    it "returns false for a blank token" do
      expect(described_class.verify("", action: "signup", request: request)).to be false
    end

    it "returns true when Google approves the token" do
      stub_request(:get, %r{\Ahttps://www\.recaptcha\.net/recaptcha/api/siteverify})
        .to_return(body: { success: true, action: "signup", score: 0.9 }.to_json)

      expect(described_class.verify("tok", action: "signup", request: request)).to be true
    end

    it "returns false when Google rejects the token" do
      stub_request(:get, %r{\Ahttps://www\.recaptcha\.net/recaptcha/api/siteverify})
        .to_return(body: { success: false }.to_json)

      expect(described_class.verify("tok", action: "signup", request: request)).to be false
    end

    it "returns false when the secret is invalid" do
      stub_request(:get, %r{\Ahttps://www\.recaptcha\.net/recaptcha/api/siteverify})
        .to_return(body: { success: false, "error-codes": [ "invalid-input-secret" ] }.to_json)

      expect(described_class.verify("tok", action: "signup", request: request)).to be false
    end

    it "returns false and reports to Sentry on a network error" do
      allow(Recaptcha).to receive(:verify_via_api_call).and_raise(Net::OpenTimeout)
      expect(Sentry).to receive(:capture_exception)

      expect(described_class.verify("tok", action: "signup", request: request)).to be false
    end
  end
end
