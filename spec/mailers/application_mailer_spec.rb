require "rails_helper"

RSpec.describe ApplicationMailer, type: :mailer do
  describe "SMTP rejection rescue" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "garbage@b.c") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: "tok").verify_email }

    it "logs a warn and does not re-raise when delivery raises Net::SMTPFatalError" do
      bad = Net::SMTPFatalError.new("550 5.1.1 no such user")
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(bad)

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected delivery/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "lets unrelated errors propagate (so Sentry still sees real failures)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(StandardError, "network blip")
      expect { mail.deliver_now }.to raise_error(StandardError, "network blip")
    end
  end
end
