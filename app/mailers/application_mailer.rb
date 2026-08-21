class ApplicationMailer < ActionMailer::Base
  # Must be at mail.playempire.org: that subdomain carries the DKIM records
  # Brevo signs with, and DMARC alignment is what gets the mail delivered.
  # The apex has no authentication of its own, so a From there would fail.
  default from: "Playempire <no-reply@mail.playempire.org>"
  layout "mailer"

  # Brevo's SMTP relay rejects garbage recipients (a bad address that slipped
  # past client- and server-side validation) with a 5xx response at the RCPT
  # stage. Public-internet noise we don't need a Sentry alert for — log and
  # drop. Other SMTP errors (auth failures, connection issues, real bugs)
  # still propagate.
  rescue_from Net::SMTPFatalError, Net::SMTPSyntaxError do |e|
    Rails.logger.warn("[mailer] Brevo rejected delivery: #{e.message}")
  end
end
