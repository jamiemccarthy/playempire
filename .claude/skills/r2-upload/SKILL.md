---
name: r2-upload
description: >
  Uploading static binary assets to Cloudflare R2 in this project (one bucket per environment,
  served via a custom assets subdomain). Load when adding images/fonts to R2, asking about
  the CDN, referencing either bucket, or reading an object back from R2 in Ruby
  (`get_object`, gzipped bodies).
---

# Uploading Static Assets to Cloudflare R2

This project uses two public R2 buckets, one per environment.

- **Dev:** `playempire-development-2` — accessed from the laptop
- **Prod:** `playempire-production-2` — same endpoint, different bucket name

Game backups have a private bucket in each environment
(`playempire-development-backups`, `playempire-production-backups`), set as
`BACKUP_BUCKET` and used only by `R2BackupUploader` (D-38). Never give those a
custom domain or an `r2.dev` address. Each environment's R2 token is limited to
its own two buckets.

All of them sit behind one S3-compatible endpoint,
`https://<account id>.r2.cloudflarestorage.com`, built from
`CLOUDFLARE_ACCOUNT_ID`. These buckets were created without a data-residency
jurisdiction; a bucket that has one is reachable only at
`https://<account id>.<jurisdiction>.r2.cloudflarestorage.com`, and answers
`AccessDenied` at the endpoint above.

Assets are served via a custom domain (typically `assets.playempire.net`). Static images live under the `/images/` prefix in the bucket.

## What the public can read

The whole production bucket is public at `assets.playempire.net`: anyone who
has or guesses a file's address can read it, unless Cloudflare blocks the
request. Never put a private file there. Game backups made before 2026-12-24
are in it until they are moved to the private bucket (#129).

A Cloudflare custom rule in the `playempire.net` zone (Security → Security
rules) blocks every path on that hostname except `/sector-animations/`:

```
(http.host eq "assets.playempire.net" and not starts_with(http.request.uri.path, "/sector-animations/"))
```

**Before linking to files in any other folder, `/images/` included, add it to
the rule.** Until then every request for them gets a 403:

```
(http.host eq "assets.playempire.net" and not starts_with(http.request.uri.path, "/sector-animations/") and not starts_with(http.request.uri.path, "/images/"))
```

Leave the production bucket's `r2.dev` address (Public Development URL) off,
because the rule doesn't apply to it. The development bucket's is on, since
development serves files from it.

As of 2026-12-24; the Cloudflare dashboard is authoritative. To check:

```bash
curl -sI https://assets.playempire.net/backups/0/x.tar.gz | head -1          # 403, blocked
curl -sI https://assets.playempire.net/sector-animations/2/x.gif | head -1   # 404, allowed but no such file
```

## Storage in this project

`config/storage.yml` defines `cloudflare` as an `S3` service pointed at
`https://<CLOUDFLARE_ACCOUNT_ID>.r2.cloudflarestorage.com`, and both development
and production use it — there is no local-disk service outside the test
environment. So everything below applies as written.

Two settings there exist only because the target is R2 and would be wrong
against real S3: `region: auto`, and `force_path_style: true`. `rails-stack`'s
`references/configuration.md` explains each.

## When and why

Assets that are editable like CSS and JS live in the GitHub repo. Assets that are large and usually rarely-edited don't belong in git since they increase the repo's disk footprint forever: put those in R2.

## Environment Variables

All credentials come from `.env` (development) or Kamal's `env.secret` (production):

```
AWS_ACCESS_KEY_ID=...
AWS_SECRET_ACCESS_KEY=...
AWS_BUCKET=playempire-development-2   # or playempire-production-2 in prod
BACKUP_BUCKET=playempire-development-backups   # private; or playempire-production-backups in prod
CLOUDFLARE_ACCOUNT_ID=...
```

There is no `AWS_ENDPOINT` or `AWS_REGION`. `config/storage.yml` hardcodes
`region: auto` and builds the endpoint out of `CLOUDFLARE_ACCOUNT_ID`, so the
commands below build it the same way rather than reading a variable the app
does not set.

## Uploading with the AWS CLI

R2 is S3-compatible. Use the `aws` CLI with `--endpoint-url`:

```bash
# Upload a single file to the images path
aws s3 cp path/to/local-file.jpg \
  s3://${AWS_BUCKET}/images/filename.jpg \
  --endpoint-url "https://${CLOUDFLARE_ACCOUNT_ID}.r2.cloudflarestorage.com"

# Upload to production bucket explicitly
aws s3 cp path/to/local-file.jpg \
  s3://playempire-production-2/images/filename.jpg \
  --endpoint-url "https://${CLOUDFLARE_ACCOUNT_ID}.r2.cloudflarestorage.com"
```

The endpoint URL is the same for both buckets — only the bucket name in the S3 URI changes.

## Accessing Uploaded Files

After upload, and once the rule in § "What the public can read" allows the folder, files are available at:
```
https://assets.playempire.net/images/filename.jpg
```

In development (before custom domain is configured), use the R2 public bucket URL or the endpoint directly.

## Reading objects back in Ruby: call `.b` on the body

`Aws::S3::Client#get_object(...).body.read` returns a String tagged UTF-8, even
for a gzipped object stored with `content_type: "application/json",
content_encoding: "gzip"` (aws-sdk-s3 1.229.0 against R2, observed 2026-11-14).
Ruby's `==` treats a UTF-8 string and a binary string holding non-ASCII bytes as
unequal, so a check like `body.byteslice(0, 2) == "\x1f\x8b".b` is always false,
the gzip is never unwrapped, and `JSON.parse` fails with
`unexpected character: '' at line 1 column 1` (the gzip header's first byte,
0x1F, prints as nothing).

Call `.b` on the body before inspecting or decompressing it:

```ruby
body = client.get_object(bucket: bucket, key: key).body.read.b
body = Zlib.gunzip(body) if body.start_with?("\x1f\x8b".b)
```

## Referencing static R2 assets in views

Build URLs from `config.active_storage.asset_host` — the environment-aware host `config/environments/development.rb` and `production.rb` set (dev: the bucket's `pub-69910bfb3d0a4f9d8e8a0a9294129c72.r2.dev` URL; prod: `assets.playempire.net`). Reading the config rather than hardcoding a host makes dev and prod just work. No view links to a static R2 file yet; the first one that does needs a helper like this in `app/helpers/application_helper.rb`:

```ruby
def r2_asset_url(path) # e.g. r2_asset_url("images/avatars/face.png")
  "#{Rails.application.config.active_storage.asset_host}/#{path}"
end
```

(Read it via `Rails.application.config.active_storage.asset_host`; the module reader `ActiveStorage.asset_host` does not exist.)

**Test-env gotcha:** in `test`, `config.active_storage.asset_host` is unset (`nil`), so these URLs come out **relative** (`/images/...`) and the assets won't load in system specs — images render blank. This is expected, not a helper bug. If an example genuinely needs the image to render, set the host for that example and restore it:

```ruby
around do |ex|
  Rails.application.config.active_storage.asset_host = "https://pub-69910bfb3d0a4f9d8e8a0a9294129c72.r2.dev"
  ex.run
ensure
  Rails.application.config.active_storage.asset_host = nil
end
```

## CORS Considerations

The R2 bucket has a CORS policy allowing GET requests from the production origin (`https://playempire.net`) and `http://localhost:3000`. Whether CORS matters depends on *how* the browser loads the asset, and the failure mode is silent:

- **No CORS needed** (no-cors load): plain `<img src>` and CSS `background-image`. These always display regardless of CORS policy.
- **CORS required** (bucket must allow the page origin, or it fails *silently*):
  - `fetch()` of the asset — e.g. copying an image to the clipboard via `ClipboardItem`
  - reading pixels from a `<canvas>` the image was drawn into (cross-origin taint)
  - JavaScript loaders like Three.js `TextureLoader`
  - **CSS `mask-image: url(<cross-origin>)`** — without CORS the mask is treated as failed and the masked element renders **completely invisible**, with no console error. Easy to misread as "my element disappeared" rather than "the mask was blocked."

**Rule of thumb:** for mask / canvas / fetch-of-bytes uses, either confirm the bucket CORS allows the origin, or serve that asset **same-origin** via Propshaft (`app/assets/images`, referenced with `asset_path`). Same-origin is the robust default for those; reserve R2 for `<img>`/background display and large, rarely-edited binaries.

If adding a new origin that fetches assets via JavaScript, update the CORS policy in the R2 dashboard (Cloudflare → R2 → bucket → Settings → CORS Policy). This is a manual step — document it in CLAUDE.md under Third-Party Services if it changes.

## Active Storage vs. Direct Upload

R2 may also be configured as the Active Storage backend (`storage.yml`). Do **not** use the AWS CLI to manage Active Storage blobs — those paths are managed by Rails. Only use this workflow for static assets that you're referencing directly by URL.
