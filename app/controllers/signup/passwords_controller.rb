class Signup::PasswordsController < ApplicationController
  allow_unauthenticated_access
  before_action :redirect_if_authenticated      # bail out cheaply if already signed in
  before_action :load_signup_session

  def new; end

  def create
    pw, confirm = params[:password], params[:password_confirmation]
    return render_error("Passwords don't match.")                  unless pw.present? && pw == confirm
    return render_error("Password must be at least 8 characters.") if pw.length < 8

    user = ActiveRecord::Base.transaction do
      @signup_session.password = pw                                     # bcrypts into password_digest
      @signup_session.save!
      u = User.create!(email_address:   @signup_session.email_address,
                       password_digest: @signup_session.password_digest)
      # Every sign-up for this address, not just this one: each holds it in plain text.
      SignupSession.where(email_address: @signup_session.email_address).delete_all
      u
    end

    cookies.delete(:signup_session_id)
    start_new_session_for(user)
    redirect_to root_path
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
    # The account already exists: found by the validation, or by the unique index
    # when another request created it a moment ago.
    raise if e.is_a?(ActiveRecord::RecordInvalid) && !e.record.errors.of_kind?(:email_address_id, :taken)

    cookies.delete(:signup_session_id)
    redirect_to new_session_path,
                alert: "An account with this email already exists. Please sign in."
  end

  private
    def load_signup_session
      id = cookies.signed[:signup_session_id]
      @signup_session = id && SignupSession.active.find_by(id: id)
      redirect_to new_session_path and return if @signup_session.nil?
    end

    def render_error(msg)
      flash.now[:alert] = msg
      render :new, status: :unprocessable_content
    end
end
