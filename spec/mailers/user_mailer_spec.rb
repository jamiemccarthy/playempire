require "rails_helper"

RSpec.describe UserMailer, type: :mailer do
  describe "#verify_email" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "new@example.com") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: signup_session.raw_token).verify_email }

    it "has the right from, to, and subject" do
      expect(mail.from).to eq([ "no-reply@mail.playempire.org" ])
      expect(mail.to).to eq([ "new@example.com" ])
      expect(mail.subject).to eq("Verify your email")
    end

    it "includes the raw token in the body URL" do
      expect(mail.html_part.body.to_s).to include("secret_token=#{signup_session.raw_token}")
    end

    it "does not leak account state in the subject" do
      expect(mail.subject).not_to match(/welcome back/i)
    end
  end

  describe "#reset_password" do
    let(:user)  { FactoryBot.create(:user, email_address: "user@example.com") }
    let(:reset) { FactoryBot.create(:password_reset, user: user) }
    let(:mail)  { UserMailer.with(reset: reset, raw_token: reset.raw_token).reset_password }

    it "has the right to and subject" do
      expect(mail.to).to eq([ "user@example.com" ])
      expect(mail.subject).to eq("Reset your password")
    end

    it "includes the raw token in the body URL" do
      expect(mail.html_part.body.to_s).to include("secret_token=#{reset.raw_token}")
    end
  end
end
