---
name: rails-html-safety
description: Build HTML safely in Rails helpers/views without reaching for `html_safe` or `raw`. Load when constructing HTML tags in Ruby, joining HTML fragments, concatenating output in helpers, or rendering user-provided HTML — i.e. any time you're tempted to write `"<div>...</div>".html_safe`. Also load when substituting HTML into `sanitize` output with `gsub`, or when HTML you built comes out escaped (`&lt;figure&gt;`) on the page. Covers `tag`, `content_tag`, `safe_join`, `sanitize`, helper `concat`, and `gsub` on a `SafeBuffer`.
---

# Building HTML safely in Rails

Source: https://andycroll.com/ruby/alternatives-to-html-safe-in-rails/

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
| Fragments to put back into `sanitize` output      | `gsub` with a block, then `html_safe` (§ 5) |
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

## 5. `gsub` and other String methods drop the safe flag

`gsub` and `sub` on a `SafeBuffer` return a plain `String`. So do `strip`,
`downcase`, `tr`, `delete` and the rest of `UNSAFE_STRING_METHODS` in
ActiveSupport's `output_safety.rb`, and their `!` versions mark the buffer
itself unsafe. This holds even when both the buffer and the replacement are
safe:

```ruby
out = "<p>%%P%%</p>".html_safe.gsub("%%P%%", tag.b("hi"))
out.class       # => String
out.html_safe?  # => false — <%= out %> escapes the whole thing, <b> included
```

The failure is escaping too much, so nothing raises. A spec that asserts on a
bare class name still passes, because the class name survives as visible text;
only an assertion on a whole tag or attribute (`have_css("figure.embed")`, or
`include('class="embed"')`) catches it.

This comes up when HTML has to be put back into `sanitize` output, for example
embeds whose tags the sanitizer allowlist would strip: put a placeholder in
the text, sanitize, then substitute each fragment. That is the case where
calling `html_safe` on the result is correct:

```ruby
html = sanitize(rendered_markdown)
embeds.each do |placeholder, fragment|
  html = html.gsub(placeholder) { fragment }  # block form, not gsub(placeholder, fragment)
end
# Safe: the base went through sanitize, and each fragment is partial or tag.*
# output, which escaped its own values. gsub returns a String, so re-mark it.
html.html_safe
```

It is only correct if all three hold:

1. The string was safe before the `gsub` (`sanitize`, ERB, or `tag.*` output).
2. Every fragment is safe HTML built from escaped parts. The poster's own text
   is never a fragment.
3. **The replacement is passed as a block.** With a string replacement, Ruby
   reads `\0`, `\&`, `` \` ``, `\'` and `\1` in it as references to the match.
   ERB escaping leaves backslashes and backticks alone, so a user-supplied
   value inside a fragment can contain `` \` ``, which pastes in everything
   before the placeholder. `sanitize` leaves `"` unescaped in text, so that
   pasted text can close an attribute and add an event handler. Checked on
   Rails 8.1.3: an `alt` value of `` caption \` `` produced
   `alt="caption <p>x" onmouseover="alert(1) …`. The block form inserts the
   fragment exactly as given.

When the fragments are being joined rather than placed inside existing HTML,
`safe_join` keeps the safe flag and none of this applies.

## Anti-patterns to flag

- `"...#{user_input}...".html_safe` — interpolating *anything* into an
  `html_safe` string. This is the case `html_safe` was warned against.
- `raw(user_input)` — same problem, different spelling.
- `arr.join("<br>").html_safe` — use `safe_join(arr, tag.br)`.
- `sanitize`-ing then `html_safe`-ing — `sanitize` already returns safe HTML.
  (The exception is when a `gsub` sits between them; see § 5.)
- `html.gsub(placeholder, fragment).html_safe` — string-form replacement
  followed by `html_safe`. Use the block form (§ 5).
- Using `html_safe` to silence "unsafe" output you didn't bother to escape —
  if the input is trusted (a constant, a literal), wrap it in `tag.*` or use
  a partial; if it's not, escaping is the whole point.

## Legitimate uses of `html_safe`

Rare, but they exist:
- Marking a literal string constant (no interpolation, no user input) as safe,
  e.g. a hardcoded SVG or icon snippet stored in a constant.
- Marking the output of a trusted HTML-producing library that doesn't already
  return a safe buffer.
- Re-marking the result of a `gsub` whose base and fragments were all already
  safe (§ 5). Without the comment, a later reader removes the call and every
  fragment comes out escaped.

In both cases, add a comment explaining *why* it's safe so the next reader
doesn't have to reverse-engineer it.
