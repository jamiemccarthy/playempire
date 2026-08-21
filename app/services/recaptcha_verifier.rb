class RecaptchaVerifier
  MIN_SCORE = 0.5

  def self.verify(token, action:, request:)
    return true unless Rails.application.config.x.enable_recaptcha == true

    return false if token.blank?

    Recaptcha.verify_via_api_call(
      token,
      secret_key:    ENV["RECAPTCHA_SECRET_KEY"],
      action:        action,
      minimum_score: MIN_SCORE,
      remote_ip:     request.remote_ip
    )
  rescue StandardError => e
    # Catches Recaptcha::RecaptchaError plus network errors
    # (Net::OpenTimeout, SocketError, etc.). Fail closed — never bypass on error.
    Rails.logger.warn("[recaptcha] verification error: #{e.class}: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
    false
  end
end
