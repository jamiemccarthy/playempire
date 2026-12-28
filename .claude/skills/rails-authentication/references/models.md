# Models

Six touchpoints: `EmailAddress`, `User`, `Session`, `SignupSession`, `PasswordReset`, and the `Current` attributes class. `User` and `Session` are amendments to what `rails generate authentication` produced; the rest are new.

## `EmailAddress`

The centralized, encrypted, HMAC-keyed email identity that `User` points at. Full model, the `EmailIdentity` module, and the design rationale (why HMAC-keyed, `.for` vs `.lookup`, the association-shadowing gotcha) live in `references/email_addresses.md` — read that before wiring `User`. In short:

```ruby
class EmailAddress < ApplicationRecord
  encrypts :address
  has_many :users
  validates :hmac, presence: true   # uniqueness is the index's job: see email_addresses.md

  def self.for(email)    = find_or_create_by!(hmac: EmailIdentity.hmac(email)) { |ea| ea.address = EmailIdentity.canonicalize(email) }
  def self.lookup(email) = find_by(hmac: EmailIdentity.hmac(email))
  # verified?/verify!, disabled?/disable!(reason:)/reenable! — see email_addresses.md
end
```

## `User`

Email lives in a centralized, encrypted `EmailAddress` table; `User` holds `email_address_id` and exposes `email_address` as a delegated string getter/setter — see `references/email_addresses.md` for the full rationale (encryption, HMAC lookup, `.for` vs `.lookup`, verify/disable state).

```ruby
class User < ApplicationRecord
  has_secure_password   # defaults on — requires password_digest presence; validates length+confirmation when password= is assigned

  has_many :sessions,        dependent: :destroy
  has_many :password_resets, dependent: :destroy

  # NOT `email_address` — an association of that name would shadow the delegated
  # getter/setter below and silently win. See references/email_addresses.md.
  # `belongs_to` is required by default, so presence of the email is validated
  # automatically. `email_address_id` is a real column, so the built-in
  # uniqueness validator applies to it directly (it can't apply to the delegated
  # `email_address` attribute, which has no backing column).
  belongs_to :email_address_record, class_name: "EmailAddress", foreign_key: :email_address_id
  validates :email_address_id, uniqueness: true

  validates :password, length: { minimum: 8 }, if: -> { password.present? }

  # Public string accessor — every controller/view/mailer/factory keeps using
  # `user.email_address` / `user.email_address = "x@y.com"` unchanged.
  def email_address = email_address_record&.address

  def email_address=(value)
    value = value.to_s.strip.downcase
    self.email_address_record = value.present? ? EmailAddress.for(value) : nil
  end
end
```

`"email_address_id".humanize` is `"Email address"` (ActiveSupport strips the trailing `_id`), so the uniqueness error reads `"Email address has already been taken"` on the form without any custom message. The validator gives the friendly error in the ordinary case; the **unique index** on `email_address_id` (`references/migrations.md`) is the backstop: when two requests both pass the validation, the second gets `RecordNotUnique` rather than a duplicate row. `Signup::PasswordsController#create` handles both errors.

Format validation (`URI::MailTo::EMAIL_REGEXP`) moves to the point of entry — the signup controller already checks it before creating anything (`references/controllers.md`). `EmailAddress.for` canonicalizes (strip + downcase) on the way in, so no `normalizes` is needed here.

The non-obvious detail: in the signup flow we **copy** the bcrypted `password_digest` from `SignupSession` into `User.create!`. We do NOT call `User#password=` in the signup flow — that would re-bcrypt the already-bcrypted digest, breaking authentication. `User.create!(email_address: session.email_address, password_digest: ...)` still works because the `email_address=` setter transparently routes the string through `EmailAddress.for`.

`has_secure_password`'s presence validation passes because `password_digest` is present (we copied it). `has_secure_password`'s confirmation+length validations are gated on `password=` being called — since we never call it during signup, those validations don't fire. Length is enforced at the controller level before we ever set `password=` on the SignupSession.

## `Session`

```ruby
class Session < ApplicationRecord
  belongs_to :user

  before_create do
    self.ip_address   ||= Current.ip_address
    self.user_agent   ||= Current.user_agent
    self.last_used_at ||= Time.current
  end
end
```

`Current` is the `ActiveSupport::CurrentAttributes` class below. Populating these on create is what makes a future Security tab cheap to build — no schema migration, just a query.

## `SignupSession`

```ruby
class SignupSession < ApplicationRecord
  EXPIRY = 24.hours

  has_secure_password validations: false   # password_digest is set in step 3, then copied to User

  attr_reader :raw_token

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  before_validation on: :create do
    @raw_token        = SecureRandom.urlsafe_base64(32)
    self.token_digest ||= self.class.digest(@raw_token)
    self.expires_at   ||= EXPIRY.from_now
  end

  scope :active,  -> { where("expires_at > ?", Time.current) }
  scope :expired, -> { where("expires_at <= ?", Time.current) }

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def self.find_active_by_token(token)
    return nil if token.blank?
    active.find_by(token_digest: digest(token))
  end
end
```

`has_secure_password validations: false` is intentional. The SignupSession holds a digest **temporarily** — we copy it to `User` where the *real* validations apply on creation. The min-length check happens at the controller level before we ever call `password=` on the SignupSession.

`@raw_token` is set in the `before_validation` callback and exposed via `attr_reader` so the controller can pass it to the mailer (the raw token never lands in the database).

### Removing signup sessions

`SignupSession` holds the candidate address in plain text until the account
exists. Two deletions bound how long it stays:

<!-- forty-dollar-claim: app/jobs/purge_expired_signup_sessions_job.rb exists when db/schema.rb has /create_table "signup_sessions"(?:(?!create_table).)*?t\.string "email_address"/m -->

- **When the account is created**, `Signup::PasswordsController#create`
  deletes every `SignupSession` for that address, inside the same transaction
  as `User.create!` (`references/controllers.md`). Deleting them all, not just
  the one used, also clears any parallel attempts for the same address.
- **When it expires unused**, `PurgeExpiredSignupSessionsJob` deletes it. It is
  scheduled hourly in `config/recurring.yml`.

With a 24-hour expiry and an hourly sweep, an abandoned address is gone within
about 25 hours.

## `PasswordReset`

```ruby
class PasswordReset < ApplicationRecord
  EXPIRY = 24.hours

  belongs_to :user

  attr_reader :raw_token

  before_validation on: :create do
    @raw_token        = SecureRandom.urlsafe_base64(32)
    self.token_digest ||= self.class.digest(@raw_token)
    self.expires_at   ||= EXPIRY.from_now
  end

  scope :active, -> { where(consumed_at: nil).where("expires_at > ?", Time.current) }

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def self.find_active_by_token(token)
    return nil if token.blank?
    active.find_by(token_digest: digest(token))
  end

  def consume!
    update!(consumed_at: Time.current)
  end
end
```

Same shape as `SignupSession` minus the password digest — `PasswordReset` is just a token holder, the password change happens directly on `User` in the controller.

## `Current` attributes

```ruby
# app/models/current.rb
class Current < ActiveSupport::CurrentAttributes
  attribute :session, :ip_address, :user_agent
  delegate :user, to: :session, allow_nil: true
end
```

Populated by the Authentication concern's `resume_session` callback (`references/controllers.md` § Authentication concern). Useful in `Session#before_create` and in any controller code that needs the current user/IP/agent.

**Don't reference `Current` from models.** It's request-global state — convenient to reach for, but it makes models hard to reason about and breaks any non-request context (rake tasks, jobs, console). The right path from a model to "the user who owns this thing" is via the model's own associations. If you find yourself wanting `Current.user` in a model callback, refactor to pass the user explicitly or move the logic to the controller / a service object.

## Why all this digest dance instead of `bcrypt`?

The token isn't a password — it's a high-entropy bearer token (`SecureRandom.urlsafe_base64(32)` = 256 bits of entropy). SHA-256 is the right hash for high-entropy inputs: fast, plenty of collision resistance, no salt needed (the input is already unique). bcrypt's slowness is a feature for low-entropy inputs (passwords) and a bug for high-entropy ones (tokens) — it would slow every link click for no security gain.

## Specs

See `references/specs.md` § Models. The non-obvious specs to write:

- `EmailAddress.for` creates one row per canonicalized address and returns the same row on a second call (case/whitespace-insensitive); `EmailAddress.lookup` finds it without creating and returns `nil` for an unknown address
- `user.email_address = "X@Y.com "` round-trips to `"x@y.com"` through the delegate, and two Users can't point at the same `EmailAddress` (custom uniqueness validation)
- `SignupSession#raw_token` is exposed once (on create) and not retrievable later (no DB column for it)
- `find_active_by_token` returns nil for an expired row, even with the right digest
- `PurgeExpiredSignupSessionsJob` deletes expired rows and leaves active ones
- `PasswordReset#consume!` flips `consumed_at`, after which the row no longer matches `active`
- `password=` on SignupSession sets `password_digest` (proves the `has_secure_password validations: false` integration)
