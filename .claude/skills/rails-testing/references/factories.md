# FactoryBot patterns

## Use explicit `FactoryBot.build` / `FactoryBot.create` — no shorthand

The shorthand (`build(:user)` without the prefix) requires either including `FactoryBot::Syntax::Methods` in every spec helper or `config.include FactoryBot::Syntax::Methods`. We opt out — explicit `FactoryBot.create(:user)` is a few extra characters, never collides with method names (some app classes define a `create` method), and is greppable.

## Sequences on every unique field

```ruby
# spec/factories/users.rb
FactoryBot.define do
  # Random strings, so no email/password pair is in a breach list.
  sequence(:email_address) { |n| "userajqvxmcroxvu#{n}@example.com" }

  factory :user do
    email_address { generate(:email_address) }
    password { "passwordnjR5ywKTD9IX" }
  end
end
```

**Why the odd credentials.** Headless Chrome checks every sign-in a system spec submits against Google's breach list, and common test pairs like `user2@example.com` / `password` are on it. A flagged sign-in makes the browser silently ignore input (`rails-turbo` skill, `references/system-specs.md` § "Clicks and keystrokes silently ignored"). The driver turns that check off, and these strings keep the factories clear of the list even where it doesn't. Chrome checks the part of the email before the `@` together with the password, so keep both random parts; the `user` and `password` prefixes are there only to make the values recognisable in logs. Use the same strings in any spec that types a password, such as the default in `sign_in_as`.

Static `email_address { "user@example.com" }` collides whenever a single example creates more than one user (the second one fails the uniqueness validation). Use one shared sequence for any field referenced by multiple factories — declare the `sequence` at file top level, then reference it via `generate(:email_address)` inside the factory block.

A common shorthand is `email_address { |n| "userajqvxmcroxvu#{n}@example.com" }` directly in the factory — that works for sequences that don't need to be shared across factories. Once two factories use the same column name, lift it to a `sequence` block.

**Hand-written fixture helpers need the same treatment, and they are the ones that get missed.** A helper in a spec file that persists several rows with one literal name works right up until a unique index lands on that column — and `save!(validate: false)`, the usual way such helpers get past a cross-state validator, skips the *validation*, not the index. The failure arrives as a batch of `ActiveRecord::RecordNotUnique` errors in one spec file, on a change that touched neither the file nor the model. Sequence the name in the helper the way a factory would:

```ruby
# instead of a literal reused on every call
def make_draft(campaign, name: "Draft #{SecureRandom.hex(4)}")
  campaign.drafts.new(name: name).tap { |d| d.save!(validate: false) }
end
```

## `traits` over per-state factories

When the same factory needs to be created in multiple states (draft, published, archived), prefer traits over `factory :draft_post, parent: :post`:

```ruby
factory :post do
  title { "A Post" }
  published_at { nil }

  trait :published do
    published_at { 1.day.ago }
  end

  trait :archived do
    archived_at { 1.hour.ago }
  end
end

# usage
FactoryBot.create(:post, :published)
FactoryBot.create(:post, :published, :archived)
```

Traits compose; per-state factories don't.

## `build_stubbed` for "I need an instance, not a DB row"

`FactoryBot.build_stubbed(:user)` returns a fully-realized instance with an `id` set, marked as persisted (so `record.persisted?` returns true), but never touches the DB. Use it whenever the spec doesn't need to query or join — much faster than `create`. Skip it when the test exercises an `after_create` callback, a uniqueness validation against existing rows, or anything that queries.

## Associations: be explicit about the parent

If your factory implicitly creates a parent (e.g. a `Post` belongs_to `:user` and the factory uses `association :user`), every `create(:post)` makes a new user. Tests that want multiple posts under one user need to pass it explicitly:

```ruby
user = FactoryBot.create(:user)
posts = FactoryBot.create_list(:post, 3, user: user)
```

Without the explicit `user:`, you'd get 3 users.

## Destroying an associated record doesn't clear the other side's cache

If a `let!` (or any factory call) builds a child with `parent: parent`, Rails auto-populates `parent`'s cached association as a side effect of `inverse_of` detection — this is the *only* time the two sides sync automatically:

```ruby
let(:user)         { FactoryBot.create(:user) }
let!(:destination) { FactoryBot.create(:destination, user: user) }  # sets user's inverse cache

it "treats the user as destination-less after the destination is destroyed" do
  destination.destroy               # destroys the row
  expect(user.destination).to be_nil  # FAILS — returns the destroyed (non-nil) object
end
```

`inverse_of` syncs on **assignment**, not on **destroy**. `child.destroy` deletes the row but never tells `parent` to forget the cached object, so `parent.child` keeps returning it (now `destroyed?`, but non-nil). Call `parent.reload` (clears every cached association) or `parent.association(:child).reset` (clears just that one) after the destroy if the rest of the example reads the association through `parent`:

```ruby
before do
  destination.destroy
  user.reload
end
```

Same caution applies in app code: after destroying a `has_one` child via its own reference, prefer the parent's bang builder (`user.create_destination!(...)`, which rebuilds and re-assigns the cache) over `child.destroy` + a bare re-read in the same request/job.

## `transient` for setup-only values

```ruby
factory :user do
  transient do
    role { :member }
  end

  email_address { generate(:email_address) }
  after(:create) do |user, evaluator|
    user.add_role(evaluator.role) unless evaluator.role == :member
  end
end

FactoryBot.create(:user, role: :admin)
```

Transient values are passed in like attributes but never reach `assign_attributes` — useful for callbacks that need configuration without polluting the model.
