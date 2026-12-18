# Mailer, views, and the client-side email gate

## Table of contents

- `ApplicationMailer`: rescue only a rejected recipient
- `recipients_for_log`: the recipient in a log line
- `UserMailer`
- View templates list
- Stimulus: reCAPTCHA controller
- Stimulus: email validator controller (validator.js, client-side gate)
- Signup form template (full example wiring everything together)
- CSS for the email indicator

---

## `ApplicationMailer`

`app/mailers/application_mailer.rb` is the lasting copy, with its spec in
`spec/mailers/application_mailer_spec.rb`. Mail goes to Brevo through Action
Mailer's own SMTP delivery.

### Rescue only a rejected recipient

Rescuing the whole SMTP error class is wrong. A garbage address arrives as
`Net::SMTPFatalError`, but so does a misconfiguration: a From address Brevo
has not verified. Rescue the class and "no signup email is being sent at all"
becomes a warn line nobody reads.

What separates the two is the enhanced status code in the SMTP reply
(RFC 3463), so the rescue goes by that:

- **5.1.1** (bad destination mailbox) and **5.1.3** (bad destination address
  syntax) are the entered address's fault. Logged and dropped.
- **5.1.7 / 5.1.8** (bad sender address) mean no mail is reaching anyone.
  Raised.
- Anything not recognized raises, so the worst case is a Sentry alert, never a
  silent failure.

A wrong SMTP login or key (`535 5.7.8`) never reaches this rescue. net-smtp
raises `Net::SMTPAuthenticationError` for it, which is not a subclass of
`Net::SMTPFatalError`, so it propagates because of its class.

Rescue `Net::SMTPFatalError` only. `Net::SMTPSyntaxError` is a protocol
problem, not a bad recipient, and should raise.

Log the status code, not `error.message`: Brevo's reply quotes the rejected
address (`550 5.1.1 <garbage@b.c>: ...`), so passing the message through would
put the address in the log.

Brevo's exact reply text for a garbage recipient had not been observed when
this was written (2026-10-16). If it turns out not to carry 5.1.1 or 5.1.3,
those rejections reach Sentry — noise, the safe direction — and the pattern can
be widened to the observed text then.

The spec delivers through `Mail::SMTP`, the delivery method production uses, and
stubs only Net::SMTP's two network steps: `start` (connect and log in) and
`sendmail` (hand over the message). Stubbing `do_delivery` to raise a hand-built
error would let a spec pair an error class with a reply that net-smtp never
raises together. The sender and unrecognized-reply examples carry the weight:
confirm that removing the `raise error unless …` line turns those red.

### `recipients_for_log`

Every mailer log line about a recipient names it through this one private
method in `ApplicationMailer`, which gives the lookup HMAC, never the address.

The HMAC is used rather than an `EmailAddress` ID because the commonest
rejection is the signup verification email, sent before any `EmailAddress` row
exists (`SignupSession` holds the candidate address). The HMAC exists for every
address, matches `email_addresses.hmac` exactly once there is a row, and is
useless without `EMAIL_HMAC_KEY`.

`message.to` is readable inside a mailer's `rescue_from` during `deliver_now`
(checked 2026-11-29 on Rails 8.1.4).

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

URLs depend on `default_url_options` per environment (dev: `localhost:3000`, production: `playempire.net`, test: `example.com`). See `references/configuration.md` § Action Mailer config.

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
- reCAPTCHA script included only when `recaptcha_site_key` is present. It's a helper method on `ApplicationController`, so a form that `create` re-renders has the key too.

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
  recaptcha_site_key_value: recaptcha_site_key,
  recaptcha_action_value: "signin"   # or "password_reset"
}
```

This must match the `action:` keyword passed to `RecaptchaVerifier.verify` in the corresponding controller. A mismatch causes silent reCAPTCHA failures in production (Google validates the action name and returns `success: false` without raising).

---

## Stimulus: email validator controller (client-side gate)

`URI::MailTo::EMAIL_REGEXP` is permissive — it accepts addresses like `a@b.c` that Brevo may then reject. The rescue in `ApplicationMailer` is a backstop; this controller is the front line.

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

`app/javascript/controllers/email_validator_controller.js` is the lasting copy. It
disables the submit button until `window.validator.isEmail` accepts the address,
with a simple pattern as the fallback while validator.js hasn't loaded.

`ISEMAIL_OPTIONS` is a top-level `const`, not inline at call sites — easier to tune without grepping.

**Do NOT tighten the server-side `URI::MailTo::EMAIL_REGEXP` check in the controller.** Permissive server + strict client + mailer rescue is the right layering. Server-side overreach causes false rejections of legitimately weird-but-valid addresses; the mailer rescue catches anything that gets past both client and server.

---

## Signup form template (full example)

The signup form is the most complex view because it carries both the reCAPTCHA Stimulus controller AND the email-validator Stimulus controller. Both run on the same form element with `data-controller="recaptcha email-validator"`.

```erb
<% if recaptcha_site_key.present? %>
  <%= javascript_include_tag "https://www.google.com/recaptcha/api.js?render=#{recaptcha_site_key}" %>
<% end %>
<%= javascript_include_tag "https://cdn.jsdelivr.net/npm/validator@13.15.35/validator.min.js",
                            integrity: "sha384-<your-real-sri-hash>",
                            crossorigin: "anonymous" %>

<%= form_with url: signup_create_path, method: :post, local: true,
              data: {
                controller: "recaptcha email-validator",
                recaptcha_site_key_value: recaptcha_site_key,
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
