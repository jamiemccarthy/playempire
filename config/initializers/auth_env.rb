# Boot-time check that production has every value the auth stack needs, and
# that reCAPTCHA is actually turned on. A misconfigured deploy fails here,
# not on the first user request. See RecaptchaVerifier and
# config/environments/production.rb (config.x.enable_recaptcha).
return if ENV["SECRET_KEY_BASE_DUMMY"].present?  # Docker assets:precompile — env not fully populated
return unless Rails.env.production?

required = {
  "SIGNUP_SHARED_SECRET"                         => ENV["SIGNUP_SHARED_SECRET"],
  "EMAIL_HMAC_KEY"                                => ENV["EMAIL_HMAC_KEY"],
  "RECAPTCHA_SITE_KEY"                            => ENV["RECAPTCHA_SITE_KEY"],
  "RECAPTCHA_SECRET_KEY"                          => ENV["RECAPTCHA_SECRET_KEY"],
  "ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"          => ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"],
  "ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"    => ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"],
  "ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"  => ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"]
}

missing = required.select { |_, v| v.blank? }.keys
raise "Missing required production env vars: #{missing.join(', ')}" if missing.any?

unless Rails.application.config.x.enable_recaptcha == true
  raise "config.x.enable_recaptcha must be true in production (set in config/environments/production.rb)"
end
