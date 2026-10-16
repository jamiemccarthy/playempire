require "rails_helper"

RSpec.describe ApplicationMailer, type: :mailer do
  describe "SMTP rejection rescue" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "garbage@b.c") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: "tok").verify_email }

    def deliver_raising(error)
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(error)
      mail.deliver_now
    end

    it "logs a warn and does not re-raise when Brevo rejects the recipient (5.1.1)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery)
        .and_raise(Net::SMTPFatalError.new("550 5.1.1 <garbage@b.c>: Recipient address rejected: User unknown"))

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected the recipient/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "also swallows the bad-mailbox-syntax form (5.1.3)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery)
        .and_raise(Net::SMTPFatalError.new("553 5.1.3 Mailbox name not allowed"))

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected the recipient/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "re-raises when the sender is rejected, so an unauthenticated From address alerts (5.1.8)" do
      expect { deliver_raising(Net::SMTPFatalError.new("553 5.1.8 Bad sender's system address")) }
        .to raise_error(Net::SMTPFatalError)
    end

    it "re-raises an authentication failure, so a wrong SMTP key alerts (5.7.8)" do
      expect { deliver_raising(Net::SMTPFatalError.new("535 5.7.8 Authentication failed")) }
        .to raise_error(Net::SMTPFatalError)
    end

    it "re-raises Net::SMTPSyntaxError, which the old rescue also swallowed" do
      expect { deliver_raising(Net::SMTPSyntaxError.new("500 Syntax error")) }
        .to raise_error(Net::SMTPSyntaxError)
    end

    it "lets unrelated errors propagate (so Sentry still sees real failures)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(StandardError, "network blip")
      expect { mail.deliver_now }.to raise_error(StandardError, "network blip")
    end
  end
end
