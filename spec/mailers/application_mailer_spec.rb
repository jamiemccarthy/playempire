require "rails_helper"

RSpec.describe ApplicationMailer, type: :mailer do
  # Delivers through Mail::SMTP, as production does, with only Net::SMTP's two
  # network steps stubbed: `start` (connect and log in) and `sendmail`.
  describe "SMTP rejection rescue" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "garbage@b.c") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: "tok").verify_email }

    before do
      mail.message.delivery_method(
        Mail::SMTP,
        address: "smtp-relay.brevo.com", port: 587, authentication: :login,
        enable_starttls: :always,
        user_name: "12345@smtp-brevo.com", password: "test-smtp-key"
      )
      allow_any_instance_of(Net::SMTP).to receive(:start) { |smtp, *_args, &block| block.call(smtp) }
    end

    def reject_at_sendmail(error)
      allow_any_instance_of(Net::SMTP).to receive(:sendmail).and_raise(error)
    end

    it "sends when Brevo accepts the message" do
      sent = []
      allow_any_instance_of(Net::SMTP).to receive(:sendmail) { |_smtp, _message, from, to| sent << [ from, to ] }

      mail.deliver_now

      expect(sent).to eq([ [ mail.from.first, [ "garbage@b.c" ] ] ])
    end

    it "logs a warn without the address, and does not re-raise, when Brevo rejects the recipient (5.1.1)" do
      reject_at_sendmail(Net::SMTPFatalError.new("550 5.1.1 <garbage@b.c>: Recipient address rejected: User unknown"))

      expect(Rails.logger).to receive(:warn)
        .with("[mailer] Brevo rejected the recipient address (5.1.1): hmac:#{EmailIdentity.hmac("garbage@b.c")}")
      expect { mail.deliver_now }.not_to raise_error
    end

    it "also swallows the bad-mailbox-syntax form (5.1.3)" do
      reject_at_sendmail(Net::SMTPFatalError.new("553 5.1.3 Mailbox name not allowed"))

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected the recipient/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "re-raises when the sender is rejected, so an unverified From address alerts (5.1.8)" do
      reject_at_sendmail(Net::SMTPFatalError.new("553 5.1.8 Bad sender's system address"))

      expect { mail.deliver_now }.to raise_error(Net::SMTPFatalError, /5\.1\.8/)
    end

    it "re-raises a fatal reply it doesn't recognize" do
      reject_at_sendmail(Net::SMTPFatalError.new("554 5.7.1 Message rejected"))

      expect { mail.deliver_now }.to raise_error(Net::SMTPFatalError, /5\.7\.1/)
    end

    it "lets an authentication failure propagate, so a wrong SMTP key alerts (5.7.8)" do
      allow_any_instance_of(Net::SMTP).to receive(:start)
        .and_raise(Net::SMTPAuthenticationError.new("535 5.7.8 Authentication failed"))

      expect { mail.deliver_now }.to raise_error(Net::SMTPAuthenticationError)
    end

    it "lets Net::SMTPSyntaxError propagate" do
      reject_at_sendmail(Net::SMTPSyntaxError.new("500 Syntax error"))

      expect { mail.deliver_now }.to raise_error(Net::SMTPSyntaxError)
    end

    it "lets unrelated errors propagate (so Sentry still sees real failures)" do
      reject_at_sendmail(StandardError.new("network blip"))

      expect { mail.deliver_now }.to raise_error(StandardError, "network blip")
    end
  end
end
