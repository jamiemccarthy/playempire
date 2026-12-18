# Migrations

Run `rails generate authentication` first — Rails 8 emits `User`, `Session`, `SessionsController`, `PasswordsController`, and an `Authentication` concern. Then layer the changes below.

## 0. New migration: `email_addresses`

Email lives in its own encrypted, HMAC-keyed table — see `references/email_addresses.md` for the full rationale. Create it **before** the `users` migration runs so `users.email_address_id` can be `NOT NULL` from the start (greenfield — no backfill).

```ruby
class CreateEmailAddresses < ActiveRecord::Migration[8.1]
  def change
    create_table :email_addresses do |t|
      t.string   :hmac,            null: false   # HMAC-SHA256 lookup key (keyed by EMAIL_HMAC_KEY)
      t.text     :address,         null: false   # Rails `encrypts :address` — ciphertext at rest
      t.datetime :verified_at
      t.datetime :disabled_at
      t.string   :disabled_reason
      t.timestamps
    end
    add_index :email_addresses, :hmac, unique: true
  end
end
```

Uniqueness of an email is enforced here (`hmac` unique index), not on `users`.

## 1. Adjust the generated `users` migration

The generator emits an `email_address` string column. **Replace it** with an FK to `email_addresses`, and keep `password_digest` (default). `password_digest` stays NOT NULL — the mid-signup state lives on `SignupSession`, not on a half-built `User`.

```ruby
# remove the generated `t.string :email_address, null: false` and its unique index
t.references :email_address, null: false, foreign_key: true, index: { unique: true }   # → email_address_id
```

The **unique** index on `email_address_id` is load-bearing: it enforces one account per address, and it's what makes the duplicate-signup race raise `ActiveRecord::RecordNotUnique` (rescued in `Signup::PasswordsController#create`) when two `SignupSession`s for the same new email both reach step 3 — the second `User.create!` collides. Without it, the second racer's `EmailAddress.for` finds the row the first just created and no constraint stops a duplicate `User`.

Add two columns:

```ruby
t.datetime :last_password_reset_sent_at  # for the 3-day per-email cooldown in PasswordResetsController
t.datetime :last_login_at                # set by Authentication#start_new_session_for
```

The `User` model names the association `email_address_record` (pointing at `email_address_id`) and delegates a public `email_address` string accessor — see `references/models.md` § User and `references/email_addresses.md` for why the association can't be named `email_address`.

## 2. Adjust the generated `sessions` migration

Add for the future Security tab (so you don't need another migration when you build it):

```ruby
t.string   :ip_address
t.string   :user_agent, limit: 1024
t.datetime :last_used_at
```

The generator already indexes `user_id`. Add a composite index for "list a user's recent sessions":

```ruby
add_index :sessions, [:user_id, :last_used_at]
```

## 3. New migration: `signup_sessions`

```ruby
class CreateSignupSessions < ActiveRecord::Migration[8.1]
  def change
    create_table :signup_sessions do |t|
      t.string   :email_address,   null: false
      t.string   :token_digest,    null: false
      t.string   :password_digest                # set at signup step 3, then copied to User
      t.datetime :expires_at,      null: false
      t.string   :ip_address
      t.timestamps
    end
    add_index :signup_sessions, :token_digest, unique: true
    add_index :signup_sessions, :email_address
  end
end
```

Nothing marks a row as used: it is deleted when its account is created, and
expired rows are deleted by an hourly job (`references/models.md` § "Removing
signup sessions"). `email_address` is plain text, and that deletion is what
limits how long it stays: at most about 25 hours. (The table still has an unused
`consumed_at` column, which `SignupSession` ignores until a migration drops it.)

Why a digest of the token, not the raw token? If the database leaks, the raw token shouldn't be reusable for the 24-hour window the link is valid. The digest is `Digest::SHA256.hexdigest(token)`. bcrypt is overkill here — the token is already high-entropy (`SecureRandom.urlsafe_base64(32)`), so SHA-256 is the right hash.

## 4. New migration: `password_resets`

```ruby
class CreatePasswordResets < ActiveRecord::Migration[8.1]
  def change
    create_table :password_resets do |t|
      t.references :user,         null: false, foreign_key: true
      t.string     :token_digest, null: false
      t.datetime   :expires_at,   null: false
      t.datetime   :consumed_at
      t.string     :ip_address
      t.timestamps
    end
    add_index :password_resets, :token_digest, unique: true
  end
end
```

Same digest pattern as `signup_sessions`.

## strong_migrations

If the project uses `strong_migrations`, all of the above are safe under its default rules — new tables with indexes, and a `NOT NULL` FK on the freshly-created (empty) `users` table. This is the greenfield path; **retrofitting** the `email_addresses` table onto a populated `users` table is the harder case (nullable FK → backfill → validate → `NOT NULL`), covered in `references/email_addresses.md` § Retrofitting and cross-referenced from `strong-migrations-pg18`. If the project is on PostgreSQL 18+, set `target_version` in `config/initializers/strong_migrations.rb` so concurrent index creation works.

## After migrating

`rails db:migrate`, then write model specs against the schema before writing controllers (see `references/models.md` and `references/specs.md`).
