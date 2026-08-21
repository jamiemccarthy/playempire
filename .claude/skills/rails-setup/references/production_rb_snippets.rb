# Snippets to merge into config/environments/production.rb. Replace
# yourdomain.com / assets.yourdomain.com as appropriate. Comments below
# explain *why* each line is load-bearing — keep them in the file so a
# future reader doesn't strip them as noise.

# --- Mailer (pick ONE block per D2.2) ---
#
# Common to both providers:
config.action_mailer.default_url_options = { host: "yourdomain.com" }
config.action_mailer.raise_delivery_errors = true

# If D2.2 = Resend:
config.action_mailer.delivery_method = :resend
# Delete the commented-out smtp_settings block that ships with rails new —
# unused under Resend.

# If D2.2 = Brevo: (replace the :resend line above with this whole block)
#   config.action_mailer.delivery_method = :smtp
#   config.action_mailer.smtp_settings = {
#     address:        "smtp-relay.brevo.com",
#     port:           587,
#     authentication: :login,
#     enable_starttls_auto: true,
#     user_name:      ENV["BREVO_SMTP_LOGIN"],   # synthetic <id>@smtp-brevo.com from D2.2
#     password:       ENV["BREVO_SMTP_KEY"],     # a real secret
#   }

# --- Active Storage on R2 ---
config.active_storage.service = :cloudflare
# `asset_host` here is read by helpers via:
#   Rails.application.config.active_storage.asset_host
# `ActiveStorage.asset_host` (module reader) does NOT exist — don't try.
#
# Timing: the custom `assets.` hostname is not attached to the bucket until
# Phase 4 step 7, but the first deploy happens at Phase 4 step 3. Set this to
# the production bucket's own public URL first — R2 → that bucket → Settings
# → Public Development URL, which looks like `https://pub-<hash>.r2.dev` — and
# change it to the line below at step 7. With the custom hostname set too early,
# every Active Storage URL points at a name that does not resolve, and the
# images are simply missing with nothing in the logs to say why.
config.active_storage.asset_host = "https://assets.yourdomain.com"

# --- SSL behind Cloudflare ---
# Cloudflare terminates TLS and forwards plain HTTP to kamal-proxy →
# Thruster. Without `assume_ssl`, Rails sees HTTP and `force_ssl` triggers
# an infinite redirect loop.
config.assume_ssl = true
config.force_ssl  = true
# Kamal's `/up` health check sends plain HTTP and no Host header — exclude
# it from both force_ssl and host_authorization, or health checks fail and
# the deploy is marked unhealthy.
config.ssl_options = { redirect: { exclude: ->(req) { req.path == "/up" } } }

# --- Host authorization ---
config.hosts = [
  "yourdomain.com",
  /.*\.yourdomain\.com/   # subdomains: assets.*, www.*, etc.
]
config.host_authorization = { exclude: ->(req) { req.path == "/up" } }

# --- Logger ---
# DELETE these two lines that ship with rails new — rails_semantic_logger
# replaces them, and leaving them in produces a doubled-up log stream:
#
#   config.log_tags = [ :request_id ]
#   config.logger   = ActiveSupport::TaggedLogging.logger(STDOUT)
