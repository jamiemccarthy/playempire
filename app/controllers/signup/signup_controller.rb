class Signup::SignupController < ApplicationController
  allow_unauthenticated_access
  before_action :redirect_if_authenticated   # applies to ALL actions including verify

  def new
    @recaptcha_site_key = ENV["RECAPTCHA_SITE_KEY"]
  end

  def create
    return rerender_form(:bad_secret)  unless valid_shared_secret?(params[:secret])
    return rerender_form(:bad_captcha) unless RecaptchaVerifier.verify(params[:recaptcha_token], action: "signup", request: request)

    email = params[:email_address].to_s.strip.downcase
    if email.present? && URI::MailTo::EMAIL_REGEXP.match?(email) && !already_registered?(email)
      send_verification_email(email)
    end
    # If a real User already exists (or the address is disabled), silently no-op.

    redirect_to signup_sent_path   # SAME destination regardless of input — anti-enumeration
  end

  def sent
  end

  def verify
    signup_session = SignupSession.find_active_by_token(params[:secret_token])
    return redirect_to(signup_new_path, alert: "Link expired or invalid.") unless signup_session

    cookies.signed[:signup_session_id] = {
      value: signup_session.id, httponly: true, same_site: :lax,
      secure: Rails.env.production?, expires: 1.hour.from_now
    }
    redirect_to signup_new_password_path
  end

  private
    # Gate check — MUST use EmailAddress.lookup (find-only), never .for. A gate
    # that created rows would let the signup form enumerate-by-populating the
    # identity table. See app/models/email_address.rb.
    def already_registered?(email)
      ea = EmailAddress.lookup(email)
      return false if ea.nil?
      ea.disabled? || ea.users.exists?
    end

    def valid_shared_secret?(submitted)
      expected = ENV["SIGNUP_SHARED_SECRET"].to_s
      ActiveSupport::SecurityUtils.secure_compare(submitted.to_s.strip.downcase, expected.downcase)
    end

    def send_verification_email(email)
      ss = SignupSession.create!(email_address: email, ip_address: request.remote_ip)
      UserMailer.with(signup_session: ss, raw_token: ss.raw_token).verify_email.deliver_later
    end

    def rerender_form(reason)
      flash.now[:alert] = case reason
      when :bad_secret  then "That isn't the right secret word."
      when :bad_captcha then "reCAPTCHA failed. Please try again."
      end
      render :new, status: :unprocessable_content
    end
end
