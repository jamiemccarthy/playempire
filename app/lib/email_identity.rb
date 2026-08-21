module EmailIdentity
  module_function

  def canonicalize(email) = email.to_s.strip.downcase

  def hmac(email)
    OpenSSL::HMAC.hexdigest("SHA256", ENV.fetch("EMAIL_HMAC_KEY"), canonicalize(email))
  end
end
