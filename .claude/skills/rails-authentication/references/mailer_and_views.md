# Mailer, views, and the client-side email gate

## Table of contents

- `ApplicationMailer` (with the Resend rescue, and Brevo's narrower one)
- `UserMailer`
- View templates list
- Stimulus: reCAPTCHA controller
- Stimulus: email validator controller (validator.js, client-side gate)
- Signup form template (full example wiring everything together)
- CSS for the email indicator

---

## `ApplicationMailer`

On Resend (for Brevo, see § "On Brevo: rescue only a rejected recipient" below):

```ruby
class ApplicationMailer < ActionMailer::Base
  default from: Rails.application.credentials.dig(:mail, :from)   # e.g. "App Name <noreply@mail.example.com>"
  layout "mailer"

  # Resend returns 422 InvalidRequestError when handed garbage input — almost always
  # a bogus email address that slipped past client- and server-side validation.
  # Public-internet noise we don't need Sentry alerts for. Log and drop.
  rescue_from Resend::Error::InvalidRequestError do |e|
    Rails.logger.warn("[mailer] Resend rejected delivery: #{e.message}")
  end
end
```

The rescue is a backstop. Other Resend error classes (network failures, auth failures, real bugs) still propagate to Sentry — only `InvalidRequestError` is swallowed. The corresponding spec must verify both branches:

```ruby
RSpec.describe ApplicationMailer, type: :mailer do
  describe "Resend::Error::InvalidRequestError rescue" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "garbage@b.c") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: "tok").verify_email }

    it "logs a warn and does not re-raise when delivery raises InvalidRequestError" do
      bad = Resend::Error::InvalidRequestError.new("Invalid `to` field.", 422, {})
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(bad)

      expect(Rails.logger).to receive(:warn).with(/Resend rejected delivery/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "lets unrelated errors propagate (so Sentry still sees real failures)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(StandardError, "network blip")
      expect { mail.deliver_now }.to raise_error(StandardError, "network blip")
    end
  end
end
```

The "lets unrelated errors propagate" branch is the load-bearing one — it stops a future refactor from broadening the rescue and silently hiding real bugs.

### On Brevo: rescue only a rejected recipient

A Brevo project sends through Action Mailer's own SMTP delivery, so there is no
`Resend::Error` class, and the code above does not apply.

Rescuing the whole SMTP error class is wrong. A garbage address arrives as
`Net::SMTPFatalError`, but so does a misconfiguration — a From address Brevo
has not verified, or a wrong SMTP key. Rescue the class and "no signup email is
being sent at all" becomes a warn line nobody reads.

What separates the two is the enhanced status code in the SMTP reply
(RFC 3463), so key the rescue on that:

- **5.1.1** (bad destination mailbox) and **5.1.3** (bad destination address
  syntax) are the entered address's fault. Log and drop.
- **5.1.7 / 5.1.8** (bad sender address) and **5.7.8** (authentication failed)
  mean no mail is reaching anyone. Raise.
- Anything not recognized raises, so the worst case is a Sentry alert, never a
  silent failure.

```ruby
class ApplicationMailer < ActionMailer::Base
  default from: Rails.application.credentials.dig(:mail, :from)
  layout "mailer"

  # Brevo rejects an undeliverable recipient with enhanced status code 5.1.1 or
  # 5.1.3 (RFC 3463): a bogus address that got past validation. Log and drop.
  # Every other SMTPFatalError re-raises — 5.1.7 / 5.1.8 (unverified From) and
  # 5.7.8 (wrong SMTP key) stop mail reaching anyone. Keyed on the RFC code,
  # not Brevo's wording, so a reply we don't recognize raises.
  RECIPIENT_REJECTED = /\b5\.1\.[13]\b/

  rescue_from Net::SMTPFatalError do |error|
    raise error unless error.message.match?(RECIPIENT_REJECTED)

    Rails.logger.warn("[mailer] Brevo rejected the recipient address: #{error.message}")
  end
end
```

Rescue `Net::SMTPFatalError` only. `Net::SMTPSyntaxError` is a protocol
problem, not a bad recipient, and should raise.

Brevo's exact reply text for a garbage recipient had not been observed when
this was written (2026-10-16). If it turns out not to carry 5.1.1 or 5.1.3,
those rejections reach Sentry — noise, the safe direction — and the pattern can
be widened to the observed text then.

The spec covers each branch. The sender and authentication examples carry the
weight: confirm that removing the `raise error unless …` line turns those red.

```ruby
RSpec.describe ApplicationMailer, type: :mailer do
  describe "SMTP rejection rescue" do
    let(:signup_session) { FactoryBot.create(:signup_session, email_address: "garbage@b.c") }
    let(:mail) { UserMailer.with(signup_session: signup_session, raw_token: "tok").verify_email }

    def deliver_raising(error)
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(error)
      mail.deliver_now
    end

    it "logs a warn and does not re-raise when Brevo rejects the recipient (5.1.1)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery)
        .and_raise(Net::SMTPFatalError.new("550 5.1.1 <garbage@b.c>: Recipient address rejected: User unknown"))

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected the recipient/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "also swallows the bad-mailbox-syntax form (5.1.3)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery)
        .and_raise(Net::SMTPFatalError.new("553 5.1.3 Mailbox name not allowed"))

      expect(Rails.logger).to receive(:warn).with(/Brevo rejected the recipient/)
      expect { mail.deliver_now }.not_to raise_error
    end

    it "re-raises when the sender is rejected, so an unverified From address alerts (5.1.8)" do
      expect { deliver_raising(Net::SMTPFatalError.new("553 5.1.8 Bad sender's system address")) }
        .to raise_error(Net::SMTPFatalError)
    end

    it "re-raises an authentication failure, so a wrong SMTP key alerts (5.7.8)" do
      expect { deliver_raising(Net::SMTPFatalError.new("535 5.7.8 Authentication failed")) }
        .to raise_error(Net::SMTPFatalError)
    end

    it "re-raises Net::SMTPSyntaxError" do
      expect { deliver_raising(Net::SMTPSyntaxError.new("500 Syntax error")) }
        .to raise_error(Net::SMTPSyntaxError)
    end

    it "lets unrelated errors propagate (so Sentry still sees real failures)" do
      allow_any_instance_of(Mail::Message).to receive(:do_delivery).and_raise(StandardError, "network blip")
      expect { mail.deliver_now }.to raise_error(StandardError, "network blip")
    end
  end
end
```

(Checked 2026-10-27 against net-smtp 0.5.1: all six pass in a fork running
this code.)

---

## `UserMailer`

```ruby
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
```

Subjects must NOT leak account state. "Welcome back" vs. "Welcome" is enumeration-adjacent — keep them neutral.

URLs depend on `default_url_options` per environment (dev: `localhost` on the project's web port, prod: `APP_HOST`, test: Rails default `www.example.com`). See `references/configuration.md` § Action Mailer config.

The raw token is passed via `params:` and used to build the URL — it's never persisted (only the SHA-256 digest lives in the database).

---

## View templates list

Required:

- `app/views/signup/signup/new.html.erb`
- `app/views/signup/signup/sent.html.erb` — the "if you don't already have an account, check your email" page; used for new emails AND known emails AND rate-limited cases (anti-enumeration)
- `app/views/signup/passwords/new.html.erb`
- `app/views/sessions/new.html.erb`
- `app/views/sessions/destroyed.html.erb` — friendly "you have been logged out"
- `app/views/password_resets/new.html.erb`
- `app/views/password_resets/sent.html.erb`
- `app/views/password_resets/edit.html.erb`
- `app/views/errors/rate_limited.html.erb` — "Whoa there. Too many tries. Wait a few minutes and try again."
- `app/views/user_mailer/verify_email.{html,text}.erb`
- `app/views/user_mailer/reset_password.{html,text}.erb`

Patterns:

- Password inputs: `<input type="password" minlength="8" required>` for cheap client-side check; server validates regardless.
- All "sent" pages share copy: "If you don't already have an account, check your email."
- No leaks like "did you mean to sign in?" branches.
- reCAPTCHA script included only when site key present.

After scaffolding the views, update existing homepage / nav links to point at the new paths (`signup_new_path`, `new_session_path`, `new_password_reset_path`).

---

## Stimulus: reCAPTCHA controller

```js
// app/javascript/controllers/recaptcha_controller.js
import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static values = { siteKey: { type: String, default: "" }, action: { type: String, default: "signup" } }

  connect() {
    if (this.siteKeyValue === "") return    // dev with no key — server passes through

    this.form = this.element.tagName === "FORM" ? this.element : this.element.closest("form")
    if (!this.form) return

    this.handleSubmit = this.handleSubmit.bind(this)
    this.form.addEventListener("submit", this.handleSubmit)
  }

  disconnect() {
    if (this.form) this.form.removeEventListener("submit", this.handleSubmit)
  }

  handleSubmit(event) {
    if (this.submitted) return
    if (typeof grecaptcha === "undefined") return

    event.preventDefault()
    grecaptcha.ready(() => {
      grecaptcha.execute(this.siteKeyValue, { action: this.actionValue }).then((token) => {
        let input = this.form.querySelector('input[name="recaptcha_token"]')
        if (!input) {
          input = document.createElement("input")
          input.type = "hidden"
          input.name = "recaptcha_token"
          this.form.appendChild(input)
        }
        input.value = token
        this.submitted = true
        this.form.submit()
      })
    })
  }
}
```

This controller's happy path calls raw `this.form.submit()` (line 153), which per spec does *not* dispatch a `submit` event — so Turbo Drive doesn't intercept it and the POST is a plain full-page navigation. But two paths *do* leave the submit for Turbo to intercept: `grecaptcha` blocked/undefined (early `return` at line 139 skips `preventDefault()`), and a blank site key (`connect()` bails at line 124, no listener attached). Turbo requires a top-level form POST to redirect, so the `create` actions `redirect_to` a `GET sent` page rather than rendering (see `references/controllers.md` and the `rails-turbo` skill's `references/views-and-forms.md` § Top-level form POSTs must redirect). Keep them redirecting regardless of the JS path.

Each form passes its own action name via `recaptcha_action_value`. The `action` Stimulus value defaults to `"signup"`, so the signup form works without explicitly setting it. Signin and password-reset views must set it explicitly:

```erb
data: {
  controller: "recaptcha",
  recaptcha_site_key_value: @recaptcha_site_key.to_s,
  recaptcha_action_value: "signin"   # or "password_reset"
}
```

This must match the `action:` keyword passed to `RecaptchaVerifier.verify` in the corresponding controller. A mismatch causes silent reCAPTCHA failures in production (Google validates the action name and returns `success: false` without raising).

---

## Stimulus: email validator controller (client-side gate)

`URI::MailTo::EMAIL_REGEXP` is permissive — it accepts addresses like `a@b.c` that the mail provider may then reject (Resend with a 422). The rescue in `ApplicationMailer`, where there is one, is a backstop; this controller is the front line.

Apply this **only on the signup form**. Signin doesn't email; password-reset only emails known users (so bad input is a no-op).

### Loading validator.js

Pin a specific version and use Subresource Integrity (SRI). **Compute the SRI hash from the actual CDN file** — never invent one or it will block the script from loading.

```sh
curl -sL https://cdn.jsdelivr.net/npm/validator@13.15.35/validator.min.js \
  | openssl dgst -sha384 -binary \
  | openssl base64 -A
```

Then in the form template:

```erb
<%= javascript_include_tag "https://cdn.jsdelivr.net/npm/validator@13.15.35/validator.min.js",
                            integrity: "sha384-<the-base64-hash-from-above>",
                            crossorigin: "anonymous" %>
```

When validator.js loads, it exposes `window.validator` with `validator.isEmail(value, options)`.

### The controller

```js
// app/javascript/controllers/email_validator_controller.js
import { Controller } from "@hotwired/stimulus"

const ISEMAIL_OPTIONS = {
  allow_utf8_local_part: false,         // reject non-ASCII local parts; flip to true for international users
  domain_specific_validation: true,     // applies provider-specific rules (e.g. Gmail's stricter rules)
  host_blacklist: []                    // project-specific: e.g. ["mailinator.com"] to block disposable domains
}

export default class extends Controller {
  static targets = ["input", "indicator", "submit"]

  connect() {
    this.update = this.update.bind(this)
    this.inputTarget.addEventListener("input", this.update)
    this.inputTarget.addEventListener("blur", this.update)
    this.update()
  }

  disconnect() {
    this.inputTarget.removeEventListener("input", this.update)
    this.inputTarget.removeEventListener("blur", this.update)
  }

  update() {
    const value = this.inputTarget.value.trim()
    const empty = value.length === 0
    const valid = !empty && this.isEmail(value)

    if (this.hasIndicatorTarget) {
      if (empty) {
        this.indicatorTarget.textContent = ""
        this.indicatorTarget.dataset.state = "empty"
      } else if (valid) {
        this.indicatorTarget.textContent = "✓ looks like a valid email"
        this.indicatorTarget.dataset.state = "ok"
      } else {
        this.indicatorTarget.textContent = "✗ doesn't look like a valid email"
        this.indicatorTarget.dataset.state = "bad"
      }
    }

    if (this.hasSubmitTarget) this.submitTarget.disabled = !valid
  }

  isEmail(value) {
    if (typeof window.validator !== "undefined" && typeof window.validator.isEmail === "function") {
      return window.validator.isEmail(value, ISEMAIL_OPTIONS)
    }
    // Fallback if validator.js hasn't loaded yet — server still gates via the
    // email regex + the mailer rescue; this just keeps the form usable.
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(value)
  }
}
```

Define `ISEMAIL_OPTIONS` as a top-level `const`, not inline at call sites — easier to tune without grepping.

**Do NOT tighten the server-side `URI::MailTo::EMAIL_REGEXP` check in the controller.** Permissive server + strict client + mailer rescue is the right layering. Server-side overreach causes false rejections of legitimately weird-but-valid addresses; the mailer rescue catches anything that gets past both client and server.

---

## Signup form template (full example)

The signup form is the most complex view because it carries both the reCAPTCHA Stimulus controller AND the email-validator Stimulus controller. Both run on the same form element with `data-controller="recaptcha email-validator"`.

```erb
<% if @recaptcha_site_key.present? %>
  <%= javascript_include_tag "https://www.google.com/recaptcha/api.js?render=#{@recaptcha_site_key}" %>
<% end %>
<%= javascript_include_tag "https://cdn.jsdelivr.net/npm/validator@13.15.35/validator.min.js",
                            integrity: "sha384-<your-real-sri-hash>",
                            crossorigin: "anonymous" %>

<%= form_with url: signup_create_path, method: :post, local: true,
              data: {
                controller: "recaptcha email-validator",
                recaptcha_site_key_value: @recaptcha_site_key.to_s,
                recaptcha_action_value: "signup"
              } do |f| %>

  <label for="secret">Secret word</label>
  <%= f.text_field :secret, id: "secret", autocomplete: "off", required: true %>

  <label for="email_address">Email address</label>
  <%= f.email_field :email_address, id: "email_address", autocomplete: "email", required: true,
                    data: { email_validator_target: "input" } %>
  <span class="email-indicator"
        data-email-validator-target="indicator"
        data-state="empty"
        aria-live="polite"></span>

  <%= f.hidden_field :recaptcha_token %>

  <%= f.submit "Send verification email", class: "btn-primary",
               disabled: true,
               data: { email_validator_target: "submit" } %>
<% end %>
```

Submit button starts `disabled: true` — JS-disabled users can't submit. This is intentional: reCAPTCHA already requires JS to compute the token, so JS is required to submit either way. The `aria-live="polite"` on the indicator gives screen reader users feedback as they type without barking on every keystroke.

---

## CSS for the indicator

```css
.email-indicator {
  display: block;
  margin: -0.6rem 0 1.0rem;
  min-height: 1.1em;            /* prevents layout shift while typing */
  font-size: 0.82rem;
}
.email-indicator[data-state="ok"]  { color: #2f6b3a; }
.email-indicator[data-state="bad"] { color: #8a3a2a; }
.btn-primary:disabled { opacity: 0.45; cursor: not-allowed; }
```

Adjust to match the project's existing form styling. The two essentials are `min-height` (no layout shift) and the disabled-button styling (clear that the button isn't clickable).
