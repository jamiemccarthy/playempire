class ApplicationMailer < ActionMailer::Base
  # Must be at mail.playempire.net: that subdomain carries the DKIM records
  # Brevo signs with, and DMARC alignment is what gets the mail delivered.
  # The apex has no authentication of its own, so a From there would fail.
  default from: "Play Empire <no-reply@mail.playempire.net>"
  layout "mailer"

  # Brevo's SMTP relay rejects an undeliverable *recipient* at the RCPT stage
  # with an enhanced status code 5.1.1 ("Bad destination mailbox address",
  # RFC 3463) or 5.1.3 (bad mailbox address syntax). That is public-internet
  # noise — a bogus address that slipped past client- and server-side
  # validation — and does not need a Sentry alert, so log it and drop it.
  #
  # A Net::SMTPFatalError whose reply does not name the recipient is re-raised,
  # and that is the point of the check. The same class carries a
  # misconfiguration that stops mail reaching anyone: 5.1.7 / 5.1.8 (a From
  # address Brevo has not authenticated). Rescue that too and "no signup or
  # password-reset mail is being delivered at all" becomes a warn line nobody
  # reads. A wrong SMTP key raises Net::SMTPAuthenticationError, a different
  # class, which is never rescued here.
  #
  # The rule keys on the RFC code, not on Brevo's wording, because the vendor
  # text for a rejected recipient has not been observed. That choice fails
  # safe: a reply we do not recognize raises and reaches Sentry instead of
  # being swallowed, so the worst case is noise, never a silent failure.
  RECIPIENT_REJECTED = /\b5\.1\.[13]\b/

  rescue_from Net::SMTPFatalError do |error|
    code = error.message[RECIPIENT_REJECTED]
    raise error unless code

    # Not error.message: Brevo's reply quotes the address.
    Rails.logger.warn("[mailer] Brevo rejected the recipient address (#{code}): #{recipients_for_log}")
  end

  private

  # Addresses are stored encrypted, so logs carry the lookup HMAC instead. To
  # find whose it is: EmailAddress.find_by(hmac: "...") for an account, or
  # compare EmailIdentity.hmac("suspect@example.com").
  def recipients_for_log = Array(message.to).map { |address| "hmac:#{EmailIdentity.hmac(address)}" }.join(", ")
end
