# Routes, Authentication concern, controllers

## Table of contents

- Routes
- Authentication concern (with the `redirect_if_authenticated` helper)
- Auth-required / auth-optional / auth-forbidden matrix
- ApplicationController
- `Signup::SignupController`
- `Signup::PasswordsController`
- `SessionsController`
- `PasswordResetsController`
- `ErrorsController#rate_limited`
- `Debug::SessionsController` (optional, prod-gated)
- reCAPTCHA wrapper service

---

## Routes

From `config/routes.rb`:

| URL | Verb | Controller#action |
|---|---|---|
| `/signup/new` | GET | `Signup::SignupController#new` |
| `/signup` | POST | `Signup::SignupController#create` |
| `/signup/sent` | GET | `Signup::SignupController#sent` |
| `/signup/verify` | GET | `Signup::SignupController#verify` |
| `/signup/password` | GET | `Signup::PasswordsController#new` |
| `/signup/password` | POST | `Signup::PasswordsController#create` |
| `/session/new` | GET | `SessionsController#new` |
| `/session` | POST | `SessionsController#create` |
| `/session` | DELETE | `SessionsController#destroy` |
| `/logout` | GET | `SessionsController#destroyed` |
| `/password_reset/new` | GET | `PasswordResetsController#new` |
| `/password_reset` | POST | `PasswordResetsController#create` |
| `/password_reset/sent` | GET | `PasswordResetsController#sent` |
| `/password_reset/edit` | GET | `PasswordResetsController#edit` |
| `/password_reset` | PATCH | `PasswordResetsController#update` |
| `/.well-known/change-password` | GET | redirect (302) to `/password_reset/new` |
| `/rate_limited` | GET | `ErrorsController#rate_limited` |
| `/debug/session` | GET | `Debug::SessionsController#show` |

`secret_token` is always a query-string param, never a path segment. Rails 7.1+ filters query-string params from logs; path segments are NOT filtered.

---

## Authentication concern

```ruby
# app/controllers/concerns/authentication.rb
module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :resume_session
    before_action :require_authentication
    helper_method :authenticated?, :current_user
  end

  class_methods do
    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
    end
  end

  private
    def authenticated? = Current.session.present?
    def current_user   = Current.user

    def redirect_if_authenticated
      redirect_to root_path, notice: "You are already signed in." if authenticated?
    end

    def require_authentication
      authenticated? || request_authentication
    end

    def request_authentication
      session[:return_to_after_authenticating] = request.url if page_load?
      redirect_to new_session_path
    end

    # Only a page the browser loaded as a whole is somewhere to send the player
    # after signing in. A JSON fetch or a Turbo frame load that arrives signed
    # out (a pane refreshing after the session ended) would otherwise become
    # the redirect target, and Turbo renders nothing for a sign-in form whose
    # redirect ends in JSON. Rails routes HEAD identically to GET, but
    # request.get? returns false for HEAD; Brakeman flags the narrower form as
    # HTTP Verb Confusion.
    def page_load?
      (request.get? || request.head?) && request.format.html? && !turbo_frame_request?
    end

    def resume_session
      Current.ip_address = request.remote_ip
      Current.user_agent = request.user_agent
      if (session_id = cookies.signed[:session_id]) && (s = Session.find_by(id: session_id))
        Current.session = s
        if s.last_used_at.nil? || s.last_used_at < 5.minutes.ago
          s.update_column(:last_used_at, Time.current)
        end
      end
    end

    def start_new_session_for(user)
      user.update_column(:last_login_at, Time.current)
      session = user.sessions.create!
      cookies.signed.permanent[:session_id] = {
        value: session.id, httponly: true, same_site: :lax,
        secure: Rails.env.production?, expires: 1.month.from_now
      }
      Current.session = session
    end

    def terminate_session
      Current.session&.destroy
      cookies.delete(:session_id)
    end
end
```

Key details:

- Checking for `request.head?` as well as `request.get?` prevents Brakeman's HTTP Verb Confusion warning.
- `last_used_at` is updated at most every 5 minutes to avoid a write per request.
- The signed permanent cookie has `httponly`, `same_site: :lax`, `secure` in prod.
- `redirect_if_authenticated` is the symmetric counterpart to `allow_unauthenticated_access`. The class method opens a controller to anonymous users; the instance method closes it to authenticated ones.

The mid-signup `signup_session_id` cookie is **NOT read here**. Only `Signup::PasswordsController` consumes it. A user mid-signup who hits any other URL gets the standard "not authenticated → /session/new" redirect — exactly what we want.

---

## Auth-required / optional / forbidden matrix

Every controller falls into one of three buckets. Be explicit per controller — don't rely on defaults.

| Bucket | How to declare | What it means |
|---|---|---|
| **Auth required** | (default — no filters needed) | Logged-out user gets redirected to `/session/new` |
| **Auth optional** | `allow_unauthenticated_access` | Page works either way (homepage, friendly logout confirmation, rate-limit page, error pages) |
| **Auth forbidden** | `allow_unauthenticated_access` + `before_action :redirect_if_authenticated` | Identity-creation flows: a logged-in user has no business there; redirect to root |

| Controller / action | Bucket |
|---|---|
| `SessionsController#new`, `#create` | Auth forbidden |
| `SessionsController#destroy` | Auth required (default) |
| `SessionsController#destroyed` (`/logout` page) | Auth optional |
| `Signup::SignupController` (all) | Auth forbidden |
| `Signup::PasswordsController` (all) | Auth forbidden |
| `PasswordResetsController` (all) | Auth optional — logged-in users use this flow to change password |
| `ErrorsController#rate_limited` | Auth optional |
| `Debug::SessionsController` | Auth optional + flag-gated (see § Debug endpoint) |

---

## ApplicationController

```ruby
class ApplicationController < ActionController::Base
  include Authentication
  helper_method :recaptcha_site_key

  private
    # The site key the sign-in, sign-up and password-reset pages load Google's
    # reCAPTCHA with, or "" to load nothing. Same flag as RecaptchaVerifier.
    def recaptcha_site_key
      return "" unless Rails.application.config.x.enable_recaptcha == true

      ENV["RECAPTCHA_SITE_KEY"].to_s
    end
end
```

The three reCAPTCHA pages call `recaptcha_site_key` from the view, never through an instance variable set in `new`. That gives two things:

<!-- forty-dollar-claim: app/controllers/**/*.rb lacks "@recaptcha_site_key =" and app/views/**/*.erb lacks "@recaptcha_site_key" when app/controllers/sessions_controller.rb exists -->

- **The gate is in one place.** A development `.env` file is loaded in test as well. Without the gate, system specs load Google's script, which refuses `localhost` and holds the form submit (`rails-turbo`'s `references/system-specs.md` § Recaptcha).
- **A re-rendered form still has the key.** `create` renders `:new` again after a wrong password. With the key set only in the `new` action, that page has no Google script and an empty site key, so the form sends no token, and in production every retry fails with "reCAPTCHA failed" until the page is reloaded. (The missing script and key were seen in a request spec in a project built from this template, 2026-12-17. The blank token and the failed retry follow from the Stimulus controller's `connect()` and `RecaptchaVerifier.verify`, read but not run, and nobody has tried it by hand in production.)

`include Authentication` should be the first include after the class declaration so its `before_action`s run before anything else.

The homepage controller (and any other "either way" page) does:

```ruby
class HomepageController < ApplicationController
  allow_unauthenticated_access
  # ...
end
```

---

## `Signup::SignupController`

```ruby
class Signup::SignupController < ApplicationController
  allow_unauthenticated_access
  before_action :redirect_if_authenticated   # applies to ALL actions including verify

  def new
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
    # identity table. See references/email_addresses.md § .for vs .lookup.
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
```

The `sent` page is reached identically whether the email was new, already a registered User, blank-but-passed-validation, or rate-limited. The only on-screen errors are for *form validation* (bad secret, bad captcha) — never about the email itself.

**`create` redirects to a dedicated `GET sent` action — it does not `render :sent`.** This is not stylistic. `/signup/new` is a top-level (non-`turbo-frame`) form, and Turbo requires a top-level form POST to respond with a redirect: a 2xx render throws `Form responses must redirect to another location` client-side (no server error, no Sentry entry — the button just animates and the page never advances). Redirecting to a shared `GET sent` page keeps the anti-enumeration property (every branch lands on the same URL) while satisfying Turbo. The `sent.html.erb` view needs no instance variables, so it works unchanged from a `GET`. See the `rails-turbo` skill (`references/views-and-forms.md`) for the general rule.

`verify` leaves the SignupSession in place — it is deleted in step 3, when the account is created. This is deliberate: a user who closes the tab can re-click the link within 24 h and still finish signup. After step 3 the link finds no row and gets "Link expired or invalid."

`secure_compare` for the shared secret is a low-cost reflex against timing attacks even though the secret isn't high-stakes.

`status: :unprocessable_content` (Rails 8 symbol) — not `:unprocessable_entity` (deprecated).

---

## `Signup::PasswordsController`

```ruby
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
      # The plain-text candidate address goes as soon as the account exists —
      # this row and any parallel attempts. See models.md § Removing signup sessions.
      SignupSession.where(email_address: @signup_session.email_address).delete_all
      u
    end

    cookies.delete(:signup_session_id)
    start_new_session_for(user)
    redirect_to "/dashboard"   # or wherever
  rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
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
```

The non-obvious bit: `User.create!` receives `password_digest:` directly — copied from the SignupSession after `password=` bcrypted it. We don't call `password=` on `User`, which would re-bcrypt. `has_secure_password` on `User` validates `password_digest` presence; that passes (it's present). The min-length check happened at the controller level before `password=` was set on SignupSession.

The rescue covers an account that already exists. If it was there before this request, the uniqueness validation on `User` raises `ActiveRecord::RecordInvalid`; if another request created it after that validation looked, the unique index raises `ActiveRecord::RecordNotUnique`. Both redirect to signin. Any other `RecordInvalid` is raised again.

`redirect_if_authenticated` runs **before** `load_signup_session` so an already-signed-in user doesn't waste a query loading the SignupSession.

---

## `SessionsController`

```ruby
class SessionsController < ApplicationController
  allow_unauthenticated_access only: [:new, :create, :destroyed]
  before_action :redirect_if_authenticated, only: [:new, :create]

  def new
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
      redirect_to(session.delete(:return_to_after_authenticating) || root_path)
    else
      flash.now[:alert] = "Email or password is incorrect."   # same message either way — anti-enumeration
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    terminate_session
    redirect_to logout_path
  end

  def destroyed
    terminate_session if authenticated?
  end
end
```

The destroy action requires authentication (default). The destroyed action (the friendly `/logout` confirmation) is auth-optional so signed-out users can still see it if they navigate there directly. It also calls `terminate_session` when the user is authenticated — `resume_session` has already run by this point, so `authenticated?` is accurate. This handles direct navigation to `/logout` (bookmark, typed URL) without going through `DELETE /session`, and makes `GET /logout` idempotent: it always leaves the user signed out.

Because mid-signup state is on `SignupSession` rather than `User`, no half-user check is needed in `create`.

---

## `PasswordResetsController`

```ruby
class PasswordResetsController < ApplicationController
  allow_unauthenticated_access

  def new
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
    redirect_to "/dashboard"
  end
end
```

Three things to verify in specs:

1. **GET `edit` is side-effect-free.** Email scanners prefetch links. If GET consumed the token or destroyed sessions, anyone who knows your email could DOS you.
2. **PATCH `update` destroys ALL existing sessions** atomically with the password change. If the user is resetting because of compromise, the attacker's session must die.
3. **3-day per-email cooldown lives here**, not in rack-attack. rack-attack throttles by IP; the cooldown protects a user from email-bombing by a rotating-IP attacker.

`PasswordResetsController` is intentionally auth-optional, not auth-forbidden — change-password-while-logged-in is out of scope (the source design says "use the forgot-password flow"), so signed-in users do reach this controller.

`create` redirects to `GET sent` rather than rendering, for the same Turbo top-level-form reason described under `Signup::SignupController` — this is the flow where a stray `render :sent` fails silently (200 with no redirect, no server-side signal) and the reset page just never advances.

---

## `/.well-known/change-password`

A plain route-level redirect, no controller: `get "/.well-known/change-password", to: redirect("/password_reset/new", status: 302)`.

This is the URL defined by the W3C "A Well-Known URL for Changing Passwords" spec (<https://www.w3.org/TR/change-password-url/>, checked 2026-09-14). Password managers (1Password, Chrome, Safari, Bitwarden) request it to find where a user can change their password, instead of guessing at a "change password" link on the page. The spec requires a temporary redirect (302, 303, or 307) — never a 301, and never serving the actual form at that URL — which is why the route passes `status: 302` explicitly; Rails' `redirect` helper defaults to 301.

It points at `/password_reset/new`, not a change-password-while-logged-in form, because this skill doesn't build one (see § "Out of scope" in SKILL.md — "use the forgot-password flow"). If a project later adds a real change-password-while-authenticated page, point this redirect at that page instead.

---

## `ErrorsController#rate_limited`

```ruby
class ErrorsController < ApplicationController
  allow_unauthenticated_access

  def rate_limited
    render :rate_limited, status: :too_many_requests
  end
end
```

The view is a friendly "Whoa there. Too many tries. Wait a few minutes and try again." — no exposed details about which throttle hit.

---

## Debug endpoint (optional)

A JSON dump of auth/session state for inspecting prod manually. Useful for troubleshooting; never returns credential material.

```ruby
# app/controllers/debug/sessions_controller.rb
module Debug
  class SessionsController < ApplicationController
    allow_unauthenticated_access
    before_action :gate

    def show
      render json: {
        auth: {
          signed_in:       authenticated?,
          current_user:    current_user && { id: current_user.id, email_address: current_user.email_address, created_at: current_user.created_at },
          current_session: Current.session && { id: Current.session.id, created_at: Current.session.created_at, user_agent: Current.session.user_agent, ip_address: Current.session.ip_address }
        },
        request: {
          session_id_cookie_present: cookies.signed[:session_id].present?,
          remote_ip:                 request.remote_ip,
          host:                      request.host,
          x_forwarded_for:           request.headers["X-Forwarded-For"],
          cf_connecting_ip:          request.headers["CF-Connecting-IP"]
        },
        misc: { rails_env: Rails.env, time: Time.current, time_zone: Time.zone.name }
      }
    end

    private
      def gate
        ok = if Rails.env.development?
          request.local?
        else
          # Project-specific: gate on a Flipper flag, an admin role, or any other signal
          # that's clearly NOT just "is signed in" (otherwise any signed-in user can dump
          # their own state, which is fine — but you'd usually want stricter).
          authenticated? && Flipper.enabled?(:debug_session, current_user)
        end
        head :not_found unless ok   # 404, not 403 — don't disclose the endpoint exists
      end
  end
end
```

Never include cookie values, password digest, session token, or any credential — only presence/metadata. Use 404 (not 403 or 401) so the endpoint doesn't disclose itself to anyone who isn't authorized.

The Flipper gate is one option among several — the project might use an admin-role check, a hardcoded user ID, or a separate `:admin_ui` flag. Use whatever the project's existing admin signal is.

**The off state needs no provisioning.** A Flipper feature that was never
created returns `false` from `Flipper.enabled?`, so this endpoint 404s in
production from the moment it ships — unlike the launch-gate flag, there is no
flag to create first.

To actually use it, enable it for one person rather than globally —
`Flipper.enable(:debug_session)` with no actor opens it to every signed-in
user. The address is not in a plain column, so
`User.find_by(email_address:)` will not find anyone; the lookup goes through
`EmailAddress`:

```ruby
bundle exec kamal console
> user = EmailAddress.lookup("your@email.com").users.first
> Flipper.enable_actor(:debug_session, user)
> Flipper.disable_actor(:debug_session, user)   # when finished
```

---

## reCAPTCHA wrapper service

```ruby
# app/services/recaptcha_verifier.rb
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
```

The gate is **`Rails.application.config.x.enable_recaptcha`**, not the presence of the secret. Set this to `true` in `config/environments/production.rb`; leave it unset everywhere else:

```ruby
# config/environments/production.rb
config.x.enable_recaptcha = true
```

Dev and test leave it unset, so the `== true` check fails and the wrapper short-circuits before any network call (see "Defense behaviors" below).

**Rails 8 gotcha:** `config.x` auto-vivifies any unset key as an empty `OrderedOptions` object, which is truthy. A bare truthiness check (`unless config.x.enable_recaptcha`) will always pass in Rails 8 — the unset state doesn't produce `nil`. Use `== true` explicitly everywhere this flag is checked. The general rule, including numbers with a fallback and how to spec the unset case, is in the `rails-stack` skill's `references/configuration.md` § `config.x`.

Why a flag and not "is the secret blank?":

- **Decouples enabled-ness from credential presence.** A developer can put a real reCAPTCHA secret in their `.env` or development credentials (to manually test the captcha flow once) without flipping every other request spec into "now actually call Google" mode. The flag stays off in test regardless.
- **Makes intent explicit.** "Captcha is on in production, off elsewhere" is a clear policy. "Captcha is on whenever the credential happens to be set" is incidental.
- **Misconfiguration is checked at boot, not at first verify.** The presence of `config.x.enable_recaptcha = true` in `production.rb` plus the `auth_env.rb` initializer's secret-presence check (see `references/configuration.md`) means a misconfigured deploy fails immediately, before any user-facing request hits the wrapper.

Defense behaviors:

- **Flag off** → returns `true` instantly. No network, no possibility of error. Used in dev, test, and any environment where captcha is intentionally disabled.
- **Flag on, blank token** → returns `false`. Standard rejection path.
- **Flag on, invalid secret** → Google returns `success: false` → gem returns `false` → request rejected. Captcha fails for all users until the key is fixed; correct fail-closed behavior.
- **Flag on, network error reaching Google** → caught by the broad rescue, returns `false`. No 500s, no bypasses.

The `Recaptcha.verify_via_api_call` method has shifted across versions of the `recaptcha` gem. Verify the API surface against the gem version you actually install — Google's API behind it (`POST /recaptcha/api/siteverify` checking `success`, `action`, `score`) is stable, but the Ruby method signatures aren't.

There is no separate `config/initializers/recaptcha.rb` — boot-time validation lives in the unified `auth_env.rb` initializer, which enforces both that the flag is on in production AND that the secret is present.

---

## Spec considerations

See `references/specs.md` for the full inventory. The single most important spec for the controller layer is the **log-filter spec** — assert that hitting `/signup/verify?secret_token=abc123` produces log lines containing `[FILTERED]` and never `abc123`. Without this spec, a future change can silently re-expose bearer tokens in logs and you won't notice until they end up in your aggregator.
