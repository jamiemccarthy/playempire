class SessionsController < ApplicationController
  allow_unauthenticated_access only: [ :new, :create, :destroyed ]
  before_action :redirect_if_authenticated, only: [ :new, :create ]

  def new
    @recaptcha_site_key = ENV["RECAPTCHA_SITE_KEY"]
  end

  def create
    unless RecaptchaVerifier.verify(params[:recaptcha_token], action: "signin", request: request)
      flash.now[:alert] = "reCAPTCHA failed. Please try again."
      return render(:new, status: :unprocessable_content)
    end

    ea   = EmailAddress.lookup(params[:email_address])   # find-only; never .for on a signin attempt
    user = ea&.users&.first
    if ea && !ea.disabled? && user&.authenticate(params[:password])
      start_new_session_for(user)
      # Signing in is something a player does on the way to a game, so land
      # them there rather than back on the front page.
      redirect_to(session.delete(:return_to_after_authenticating) || games_path)
    else
      flash.now[:alert] = "Email or password is incorrect."   # same message either way — anti-enumeration
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    terminate_session
    redirect_to logout_path, status: :see_other
  end

  def destroyed
    terminate_session if authenticated?
  end
end
