---
name: rails-html-safety
description: Build HTML safely in Rails helpers/views without reaching for `html_safe` or `raw`. Load when constructing HTML tags in Ruby, joining HTML fragments, concatenating output in helpers, or rendering user-provided HTML — i.e. any time you're tempted to write `"<div>...</div>".html_safe`. Covers `tag`, `content_tag`, `safe_join`, `sanitize`, and helper `concat`. Source: https://andycroll.com/ruby/alternatives-to-html-safe-in-rails/
---

# Building HTML safely in Rails

`html_safe` and `raw` mark a string as trusted and skip Rails' XSS escaping. Any
interpolated user input in that string goes straight to the browser unescaped.
The framework already has tools that produce safe HTML *and* escape their
inputs — use them instead. `html_safe` should be a last resort, not a default.

## When to use which

| You have                                          | Use                |
|---------------------------------------------------|--------------------|
| You're building an HTML element from scratch      | `tag` / `content_tag` |
| An array of strings/fragments to join with markup | `safe_join`        |
| User-provided HTML (rich text from a form)        | `sanitize`         |
| Multiple fragments to append in a helper block    | `concat`           |
| A plain string you want escaped                   | `h(str)` (default in ERB `<%= %>`) |

If none of these fit and you're still reaching for `html_safe`, stop and
re-read the input — there's almost always a tool that fits.

## 1. `tag` for building elements

The `tag` helper (Rails 5.1+) builds elements with content and attributes both
HTML-escaped automatically. Result is a `SafeBuffer`.

```ruby
# Bad — interpolates unescaped user input
def status_badge(label, color)
  "<span class='badge badge-#{color}'>#{label}</span>".html_safe
end

# Good
def status_badge(label, color)
  tag.span(label, class: "badge badge-#{color}")
end
```

Nest by passing a block or a tag result as content:

```ruby
tag.div(class: "card") do
  tag.h2(post.title) + tag.p(post.body)
end
```

`content_tag(:span, label, class: ...)` is the older equivalent — both are
fine, but `tag.span` reads better in new code.

## 2. `safe_join` for joining fragments

`Array#join` on a mix of safe and unsafe strings produces an *unsafe* string,
which then either gets escaped wholesale (mangling your tags) or `html_safe`'d
(unescaping user input). `safe_join` escapes only the unsafe parts and joins
with a separator that's treated as safe.

```ruby
# Bad
def formatted_address(user)
  [user.street, user.city, user.postcode].compact.join("<br>").html_safe
end

# Good — user fields escaped, <br> preserved
def formatted_address(user)
  safe_join([user.street, user.city, user.postcode].compact, tag.br)
end
```

Separator can be any string or safe buffer. Without a separator, defaults to
empty string.

## 3. `sanitize` for user-provided HTML

When a user submits HTML (rich text editor, markdown rendered to HTML, etc.),
`sanitize` retains an allowlist of tags/attributes and strips everything else,
including `<script>` and event handlers like `onclick=`.

```ruby
def render_comment(comment)
  sanitize(comment.body_html)
end
```

Tighten the allowlist when the default is too permissive:

```ruby
sanitize(comment.body_html, tags: %w[p strong em a], attributes: %w[href])
```

Configure app-wide defaults in `config/application.rb` via
`config.action_view.sanitized_allowed_tags` / `_attributes` if you want a
narrower default everywhere.

## 4. `concat` inside helpers

In a helper that takes a block, use `concat` to append fragments to the output
buffer instead of building a big string and `html_safe`-ing it.

```ruby
def labeled_section(title, &block)
  concat tag.h2(title)
  concat tag.section(capture(&block))
end
```

`capture` runs the block and returns its output as a safe buffer; `concat`
appends to the surrounding `<%= %>` buffer.

## Anti-patterns to flag

- `"...#{user_input}...".html_safe` — interpolating *anything* into an
  `html_safe` string. This is the case `html_safe` was warned against.
- `raw(user_input)` — same problem, different spelling.
- `arr.join("<br>").html_safe` — use `safe_join(arr, tag.br)`.
- `sanitize`-ing then `html_safe`-ing — `sanitize` already returns safe HTML.
- Using `html_safe` to silence "unsafe" output you didn't bother to escape —
  if the input is trusted (a constant, a literal), wrap it in `tag.*` or use
  a partial; if it's not, escaping is the whole point.

## Legitimate uses of `html_safe`

Rare, but they exist:
- Marking a literal string constant (no interpolation, no user input) as safe,
  e.g. a hardcoded SVG or icon snippet stored in a constant.
- Marking the output of a trusted HTML-producing library that doesn't already
  return a safe buffer.

In both cases, add a comment explaining *why* it's safe so the next reader
doesn't have to reverse-engineer it.
