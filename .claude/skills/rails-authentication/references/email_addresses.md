# Centralized `EmailAddress` identity table

A user's email lives in its own `email_addresses` table, not in a plaintext `users.email_address` column. `User` points at an `EmailAddress` row and exposes `email_address` as a delegated getter/setter, so every controller/view/mailer/factory that reads `user.email_address` keeps working unchanged.

Why centralize instead of a plain column:

- **Email is PII/GDPR-weighted** — it belongs encrypted at rest, in one place, not duplicated across every table that references a person.
- **Verify/disable state lives with the address**, once, rather than being re-implemented per referencing table. A bounce/complaint webhook (see `references/webhooks.md`) disables the `EmailAddress`, and every code path that routes through it is gated in one shot.
- **Lookup is HMAC-keyed**, so an equality search never requires decrypting the column or storing a plaintext copy.

## The model

```ruby
class EmailAddress < ApplicationRecord
  encrypts :address

  has_many :users   # one has_many per table that references an email identity

  # No uniqueness validation: the unique index is what `for` relies on when two
  # requests create the same row at once, and a validation would raise first.
  validates :hmac, presence: true

  def self.for(email)
    find_or_create_by!(hmac: EmailIdentity.hmac(email)) { |ea| ea.address = EmailIdentity.canonicalize(email) }
  end

  def self.lookup(email)
    find_by(hmac: EmailIdentity.hmac(email))
  end

  def verified? = verified_at.present?
  def verify!   = update!(verified_at: Time.current) unless verified?

  def disabled? = disabled_at.present?
  def disable!(reason:) = update!(disabled_at: Time.current, disabled_reason: reason) unless disabled?
  def reenable!         = update!(disabled_at: nil, disabled_reason: nil)
end
```

Table: `hmac` (string, unique index, not null), `address` (text, encrypted), `verified_at`, `disabled_at`, `disabled_reason`, timestamps. See `references/migrations.md`.

### No uniqueness validation on `hmac`

When two requests create the same address at once, `find_or_create_by!` rescues
the unique index's error (`RecordNotUnique`) and returns the other request's
row. A uniqueness validation would raise `RecordInvalid` first, which it doesn't
rescue. `.database_consistency.yml` turns off the checker that asks for one
(`index_email_addresses_on_hmac`). The general rule is in the `rails-stack`
skill's `references/gems.md` § database_consistency.

### `encrypts :address` needs three keys before it will run

`encrypts` requires `primary_key`, `deterministic_key` and `key_derivation_salt`
to be resolvable before any encrypted attribute is read or written. Without
them the first call to `EmailAddress.for` or `.lookup` raises
`ActiveRecord::Encryption::Errors::Configuration: Missing Active Record
encryption credential`. That is the first signup request, not an edge case —
the class itself loads fine, so nothing fails until something actually
encrypts.

Generate the three with `bin/rails db:encryption:init`. It only generates keys
— no database, no running app, no production access — and prints the YAML to
copy from. Run it once per environment; development, test and production each
get their own values, and one environment's keys must never be reused in
another.

**`config/application.rb` sets them from `ENV`, and the assignment has to
stay there.** A `config/initializers/*.rb` file is too late:
the value lands in `config.active_record.encryption` but never reaches
`ActiveRecord::Encryption.config`, and nothing reports a problem until the
first encrypted read. This is the same constraint as `solid_queue.connects_to`
in `references/rate_limiting.md` § Pre-flight, for the same reason. (Checked
on Rails 8.1.3 in 2026-08: the identical assignment takes effect from
`application.rb` and does not from an initializer.)

Because the railtie reads these in **every** environment, CI needs them too.
This project gives the spec jobs their own throwaway values rather than the
production keys: the `test` and `system-test` jobs in `.github/workflows/ci.yml`
set the three `ACTIVE_RECORD_ENCRYPTION_*` names to `dummy` inline, with a
comment saying why that is safe.

`has_many :users` is written for symmetry with any other table that references an email identity, but in this skill an email maps to **at most one account** — `users.email_address_id` carries a unique index (`references/migrations.md`), so `ea.users` returns zero or one row. That unique index also stops two concurrent signups from creating two accounts.

`EmailIdentity` is a tiny standalone module (`app/lib/email_identity.rb`):

```ruby
module EmailIdentity
  module_function

  def canonicalize(email) = email.to_s.strip.downcase

  def hmac(email)
    OpenSSL::HMAC.hexdigest("SHA256", ENV.fetch("EMAIL_HMAC_KEY"), canonicalize(email))
  end
end
```

`config/initializers/auth_env.rb` checks at boot that production has `EMAIL_HMAC_KEY`.

## The three design decisions worth internalizing

**HMAC-keyed lookup, not a plain digest.** A plain `SHA256(canonicalized_email)` lookup key is a rainbow-table target: anyone who reads the `hmac` column (a DB leak, a support tool, a careless log) can test candidate addresses offline against it. Keying the digest with a secret makes that infeasible without the key.

**HMAC lookup independent of the encryption.** Rails' `encrypts :address, deterministic: true` would also give an equality-searchable encrypted column, but then lookup is coupled to the encryption scheme — a future key rotation or library change breaks lookups too. Keeping the HMAC and the encryption independent lets you rotate either one without touching the other.

**`.for` (find_or_create) vs `.lookup` (find-only) is the anti-enumeration boundary.** This is the load-bearing rule, not just two convenience methods:

- Every **gating** check — "does this address already have an account?", "is signin allowed?" — must use `.lookup`. Merely *checking whether an address exists* must never create a permanent row, or an attacker enumerating addresses via the signup form silently populates the table.
- Only an action that actually **uses** the address — creating a `User`, materializing the identity for a real account — should call `.for`.

The two methods look almost interchangeable, so state the rule wherever they appear: reach for `.lookup` by default; `.for` only when you're committing to a real account.

## The gotcha: association name shadows the column

Do **not** name the association `email_address` — Rails' association-generated reader/writer silently wins over any accessor of the same name. `user.email_address` would return the association object (or `nil`) instead of the string, `EmailIdentity.hmac(nil)` produces the same HMAC for every row, and the unique index trips on the *second* row a backfill touches. No error, invisible until volume exposes it.

Name the association `email_address_record` and hand-write the public `email_address` getter/setter as thin delegates:

```ruby
belongs_to :email_address_record, class_name: "EmailAddress", foreign_key: :email_address_id

def email_address = email_address_record&.address

def email_address=(value)
  value = value.to_s.strip.downcase
  self.email_address_record = value.present? ? EmailAddress.for(value) : nil
end
```

The delegate is the whole seam. Because `user.email_address` and `user.email_address = "x@y.com"` still work, every existing controller, view, mailer, and factory keeps working unchanged — including `User.create!(email_address: session.email_address, ...)`, whose setter transparently routes through `EmailAddress.for`. One factory consequence: because the setter calls `.for` (a `find_or_create_by!`), even `FactoryBot.build(:user)` / `build_stubbed(:user)` creates an `EmailAddress` row — the User factory can't be fully DB-free while it assigns an email. Uniqueness of an address is enforced by the unique index on `email_addresses.hmac`; one-account-per-address by the unique index on `users.email_address_id`, with `validates :email_address_id, uniqueness: true` on `User` for the readable error. Validate the real FK column (`email_address_id`), not the delegated `email_address` attribute — the built-in uniqueness validator needs a backing column. See `references/models.md`.

## Where the identity is materialized

`User` is the identity holder: `users.email_address_id` is `NOT NULL` and points at an `EmailAddress` from the first migration. The `EmailAddress` row is created exactly when the `User` is — via the setter's `.for` call inside `User.create!` at signup step 3.

`SignupSession` deliberately keeps its own plain `email_address` **string** column (the transient candidate email) rather than an FK. Reasoning: a `SignupSession` is ephemeral (24 h) pre-account state, and routing it through `.for` would litter the identity table with rows for abandoned or spammed signup attempts. The identity is materialized only when a real account is created, and at that moment every `SignupSession` for the address is deleted, so the plain-text copy lasts only as long as the attempt does; abandoned ones are deleted within about 25 hours (`references/models.md` § "Removing signup sessions"). The signup gate still checks disable/existing-account state through `EmailAddress.lookup` (find-only) — see `references/controllers.md`. If a project later needs verify/disable state on pre-account records, add the FK then; it's a pure addition.

## Greenfield build order (the default)

1. `rails generate authentication` as normal, but before running its migration, add the `email_addresses` migration, the `EmailAddress` model, and `EmailIdentity` alongside it.
2. Point `users.email_address_id` at it with `null: false` from the first migration — no backfill, no dual-write, no check-constraint dance.
3. Use `email_address_record` + the delegate getter/setter from day one, even with no legacy column to collide with — it's what makes adding another email-referencing table later a pure addition instead of a refactor.
4. Signup/signin/password-reset controllers read via `EmailAddress.lookup` and write via the `User` setter's `.for` from the start.

One migration, one deploy, no rollout risk. This is the whole reason to build it in rather than retrofit.

## Retrofitting onto an existing `users.email_address` column (live app)

Only relevant if you're adding this to an app that already shipped a plaintext column. Three deploys, each independently deployable and rollback-safe through the second. This is the error-prone path — get the deploy boundaries wrong and you get a brief outage.

**0a — expand (additive, no behavior change).** Ship the `email_addresses` table/model, `EMAIL_HMAC_KEY`, and a **nullable** `users.email_address_id` FK + unique index (`add_foreign_key ..., validate: false` then a separate `validate_foreign_key` migration — see `strong-migrations-pg18` for why the split is required on a populated table). Dual-write: every write to `user.email_address=` also creates/looks-up the `EmailAddress` and sets the FK, but reads and auth still come from the plaintext column. Backfill existing rows in a batched, idempotent rake task run *after* the deploy (`find_each(batch_size: 500)`, re-querying the nil-FK scope per batch), never inside the migration.

**0b — switch (behavior change, still rollback-safe).** Flip signin/password-reset/signup to read via `EmailAddress.lookup` (HMAC lookup, disabled-address rejection, anti-enumeration uniformity). Keep dual-writing the plaintext column so a rollback to 0a's code is still valid. Watch this deploy closely — it's the one that changes auth behavior.

**0c — contract (cleanup, only once 0b is proven).** Add `NOT NULL` to `users.email_address_id` (via strong_migrations' add-constraint-`validate: false` → validate → `change_column_null` → drop-constraint dance). Stop dual-writing, remove the dead `normalizes :email_address` / sync callbacks, and drop the plaintext column.

**Never collapse 0b and 0c into one deploy.** Kamal's rolling restart runs old and new code side-by-side for several seconds. If an old container is still dual-writing the plaintext column and that column is already gone, in-flight requests error. The column drop and the switch-over cannot share a deploy — it's tempting because it "saves a deploy," and it's the mistake to avoid.
