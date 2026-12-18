require "rails_helper"

# Guards config/initializers/job_argument_logging.rb.
RSpec.describe "Job argument logging" do
  include ActiveJob::TestHelper

  let(:captured) { SemanticLogger::Test::CaptureLogEvents.new }

  before { allow(ActiveJob::Base).to receive(:logger).and_return(captured) }

  def logged_text = captured.events.map { |event| [ event.message, event.payload ].inspect }.join("\n")

  it "leaves the raw token out of the log when a password-reset email is queued" do
    reset = FactoryBot.create(:password_reset)

    UserMailer.with(reset: reset, raw_token: "raw-token-QX7").reset_password.deliver_later

    expect(logged_text).to include("ActionMailer::MailDeliveryJob")
    expect(logged_text).not_to include("raw-token-QX7")
  end

  it "leaves the raw token out of the log when a sign-up email is queued and sent" do
    signup_session = FactoryBot.create(:signup_session)

    perform_enqueued_jobs do
      UserMailer.with(signup_session: signup_session, raw_token: "raw-token-QX7").verify_email.deliver_later
    end

    expect(logged_text).to include("Performed ActionMailer::MailDeliveryJob")
    expect(logged_text).not_to include("raw-token-QX7")
  end
end
