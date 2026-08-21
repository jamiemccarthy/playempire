class PasswordResetsController < ApplicationController
  allow_unauthenticated_access

  def new
    @recaptcha_site_key = ENV["RECAPTCHA_SITE_KEY"]
  end

  def create
    if RecaptchaVerifier.verify(params[:recaptcha_token], action: "password_reset", request: request)
      ea = EmailAddress.lookup(params[:email_address])   # find-only; never .for
      if ea && !ea.disabled? && (user = ea.users.first)
        if user.last_password_reset_sent_at.nil? || user.last_password_reset_sent_at < 3.days.ago
          reset = user.password_resets.create!(ip_address: request.remote_ip)
          user.update_column(:last_password_reset_sent_at, Time.current)
          UserMailer.with(reset: reset, raw_token: reset.raw_token).reset_password.deliver_later
        end
        # else: silently skip — protects the legitimate user from email harassment
      end
    end
    redirect_to sent_password_reset_path   # always the same anti-enumeration destination
  end

  def sent
  end

  def edit
    # NO SIDE EFFECTS — email scanners prefetch this URL.
    @reset = PasswordReset.find_active_by_token(params[:secret_token])
    return redirect_to(new_password_reset_path, alert: "Link expired or invalid.") unless @reset
    @secret_token = params[:secret_token]   # passes through to the form as a hidden field
  end

  def update
    reset = PasswordReset.find_active_by_token(params[:secret_token])
    return redirect_to(new_password_reset_path, alert: "Link expired or invalid.") unless reset

    pw, confirm = params[:password], params[:password_confirmation]
    if pw.blank? || pw != confirm || pw.length < 8
      flash.now[:alert] = "Passwords must match and be at least 8 characters."
      @reset, @secret_token = reset, params[:secret_token]
      return render(:edit, status: :unprocessable_content)
    end

    user = reset.user
    ActiveRecord::Base.transaction do
      user.update!(password: pw)         # has_secure_password re-bcrypts into password_digest
      user.sessions.destroy_all          # revoke ALL existing sessions, including any attacker session
      reset.consume!
    end

    start_new_session_for(user)
    redirect_to root_path
  end
end
