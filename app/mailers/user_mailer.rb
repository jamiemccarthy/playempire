class UserMailer < ApplicationMailer
  def verify_email
    @signup_session = params[:signup_session]
    @raw_token      = params[:raw_token]
    @url            = signup_verify_url(secret_token: @raw_token)
    mail to: @signup_session.email_address, subject: "Verify your email"
  end

  def reset_password
    @reset     = params[:reset]
    @raw_token = params[:raw_token]
    @url       = edit_password_reset_url(secret_token: @raw_token)
    mail to: @reset.user.email_address, subject: "Reset your password"
  end
end
