# Launch gate (Flipper-based)

Convention: every project starts gated behind a Flipper flag named
`:f<YYYYMM>_launched`, where YYYYMM is the year and month at the time the
project was created. The `f` prefix namespaces date-keyed flags so they
don't collide with feature flags later on. Auto-derive from the current
month — don't ask the user to invent a name.

## ApplicationController

Substitute `<chosen_name>` below with the snake_case form of the
controller name chosen at D0.3 (default `homepage`):

```ruby
class ApplicationController < ActionController::Base
  before_action :enforce_launch_gate

  private

  def enforce_launch_gate
    return if launched? || Rails.env.development?

    if request.path == "/"
      render "<chosen_name>/coming_soon", status: :ok
    else
      raise ActionController::RoutingError, "Not Found"
    end
  end

  def launched?
    Flipper.enabled?(:fYYYYMM_launched)   # replace YYYYMM
  end
end
```

The `Rails.env.development?` bypass is the important part: dev always
sees the real app, prod sees the gate until the user flips the flag in
production console.

For tests that need to exercise the gate itself, stub `launched?` or
enable the flag in `before(:each)` — don't rely on env detection in test.

## Coming-soon page

A minimal `app/views/<chosen_name>/coming_soon.html.erb` is fine — the
user will design later. Just enough to prove the gate is working:

```erb
<h1>Coming soon</h1>
<p>This site is in private beta.</p>
```

## To launch (later, in production)

```bash
kamal app exec -i 'bundle exec rails runner "Flipper.enable(:fYYYYMM_launched)"'
```

Or via the mounted Flipper UI at `/flipper` once auth is wired up
(behind the rails-authentication skill).

## Flipper in dev scripts: capture and restore, never force

Any throwaway `rails runner` / console script that needs a flag in a particular state must **capture the current value and restore it in an `ensure` block** — never bracket the work with a bare `Flipper.enable(:x)` at the top and `Flipper.disable(:x)` at the bottom. An unconditional trailing `disable` clobbers a flag the developer deliberately turned on to inspect behavior in the browser, silently flipping their environment mid-session:

```ruby
was = Flipper.enabled?(:my_flag)
Flipper.enable(:my_flag)
begin
  # ... work ...
ensure
  Flipper.disable(:my_flag) unless was
end
```

Better still, don't touch the global flag at all: exercise the code through the same path the app uses (which resolves the flag itself), or pass an actor, so the environment is never mutated. Assume the developer's current flag state is intentional and must survive any script.

## Follow-up: Content Security Policy when you customize the homepage

The `coming_soon.html.erb` placeholder is intentionally bare — no
external scripts, fonts, or images. When the user replaces it with a
real homepage that pulls from external origins (Google Fonts, cdnjs,
remote images), the bundled CSP initializer at
`config/initializers/content_security_policy.rb` needs corresponding
directives uncommented. Common additions:

```ruby
# config/initializers/content_security_policy.rb
Rails.application.configure do
  config.content_security_policy do |policy|
    policy.font_src   :self, "https://fonts.gstatic.com"
    policy.style_src  :self, "https://fonts.googleapis.com"
    policy.script_src :self, "https://cdnjs.cloudflare.com"  # any pinned CDN
    policy.img_src    :self, :data, :blob, "https:"          # :blob if generating canvas/Three.js textures
  end
end
```

Notes:
- Anything pinned in `config/importmap.rb` from a CDN must be listed in
  `script_src`.
- `:blob` is needed only if the page generates images at runtime in
  JavaScript (canvas-derived textures, decoded blobs).
- Don't enable CSP until the homepage's external dependencies are
  finalized — debugging "why isn't the font loading?" via CSP report
  lines is tedious.

This is a follow-up, not a Phase-3 step. Flagged here so it's not
forgotten when the user moves on from the placeholder.
