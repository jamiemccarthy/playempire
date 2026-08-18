class ApplicationMailer < ActionMailer::Base
  # Must be at mail.playempire.org: that subdomain carries the DKIM records
  # Brevo signs with, and DMARC alignment is what gets the mail delivered.
  # The apex has no authentication of its own, so a From there would fail.
  default from: "Playempire <no-reply@mail.playempire.org>"
  layout "mailer"
end
