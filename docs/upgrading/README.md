# Upgrade notes

A project built from forty-dollar-rails takes later template changes with the
`forty-dollar-upgrade` skill. A diff shows what text changed. It doesn't show
what the change means for a project's own code, and that meaning is what a
session doing the upgrade most often misses: a skill passage describing a bug
fix lands in the project's docs while the bug stays in its code.

The person making a change upstream knows what it means and how to tell
whether a project has the problem. An upgrade note writes that down once, in a
form `bin/upgrade-notes` can check:

```bash
bin/upgrade-notes <sync point> forty-dollar-rails/main   # the notes added in that range, checked here
bin/upgrade-notes --lint                                 # the notes' own syntax; CI runs this
```

This directory holds the notes, this file, and `options.yml`. A project takes
this file and `options.yml` whole on every upgrade. It doesn't copy the notes
in: `bin/upgrade-notes` reads them from upstream.

## When to write one

Write a note, **in the same commit as the change**, when the change:

- fixes a bug that a project built earlier may have in its own code (kind `bug`),
- adds or changes a script, a CI job, the secret guard, or anything else that
  runs (kind `tooling`),
- changes what the skills tell a reader to do in a way a project has to act on,
  such as a renamed section other files point at, or a new option (kind `docs`).

A wording change, a new fact in a skill, or a fix to the template's own build
needs no note; the diff covers it.

## The format

The file is `docs/upgrading/YYYY-MM-DD-<a-few-words>.md`, dated the day it is
written. It has a title, one `upgrade` block, and three sections:

````markdown
# Sign-in fails after one wrong password when reCAPTCHA is on

```upgrade
kind bug
applies when app/controllers/sessions_controller.rb exists
done when app/controllers/**/*.rb lacks "@recaptcha_site_key ="
done when app/views/**/*.erb lacks "@recaptcha_site_key"
```

## What changed upstream

What the template does now, and the commit or files.

## Who it affects

Which projects, in words, including anything the checks can't see.

## What to do

The steps in order. A code change comes first, with a spec that fails before
it; the skill text that describes the code comes after, in the same commit.
````

An optional `## What not to bring over` section names what a project should
leave out.

### The `upgrade` block

| Line | Meaning |
|---|---|
| `kind bug`, `kind tooling` or `kind docs` | Required. `bin/upgrade-notes` lists bugs first. |
| `applies when <conditions>` | The note concerns this project only if these hold. Several `applies` lines must all hold. With none, the note applies everywhere. |
| `done when <conditions>` | This project has taken the change once these hold. Several `done` lines must all hold. With none, the note is READ: a person decides. |
| `# ...` | A comment. |

Write `done` conditions that check the **code**, not the docs, whenever the
change is about code. A note whose `done` passes when only the skill text was
copied in has missed its point.

A project that decides not to take a note records it in
`.forty-dollar-rails.json` with the note's name, and `bin/upgrade-notes` then
lists it as DECLINED:

```json
{"date": "2026-12-20", "note": "2026-12-17-mail-job-arguments", "decision": "Mail goes out synchronously; no mail jobs."}
```

## The check language

Upgrade notes, claims in skills (below), and `options.yml` share one small
language. A condition is one of:

| Condition | Holds when |
|---|---|
| `PATH exists` | a file matches PATH |
| `PATH missing` | no file matches PATH |
| `PATH has PATTERN` | some file matching PATH contains PATTERN |
| `PATH lacks PATTERN` | no file matching PATH contains PATTERN (also when no file matches) |
| `option NAME is VALUE` | `.forty-dollar-rails.json` records that value for the option |
| `option NAME is-not VALUE` | it records another value |

- **PATH** is relative to the repository root and may be a glob:
  `app/**/*.rb`, `config/{application,production}.rb`. Paths to secrets files
  (`.env`, `.kamal/secrets`, `config/master.key`, `config/credentials/*.key`)
  are refused.
- **PATTERN** is `"literal text"` or a Ruby `/regex/` with optional `i`, `m`
  and `x` flags. Either is searched for in the whole file, so a regex can span
  lines with `m`: `/create_table "users"(?:(?!create_table).)*?t\.string "email_address"/m`
  finds that column in that table and in no other.
- Join conditions with `and`. There is no `or`: write two notes, or two claims.
- An `option` test where the project records no options, as in the template
  itself, is neither true nor false. A claim depending on one is skipped, and
  a note depending on one is UNKNOWN.

Prefer a condition on the code to an `option` test when the code shows the
answer. `config/environments/production.rb has "smtp-relay.brevo.com"` is true
exactly when the project sends through Brevo, whatever its records say.

## Marking skill text so tools can check it

`bin/check-skills` runs in CI and at the end of every upgrade. These markers in
a skill or in CLAUDE.md give it something to check.

### A claim: text that says what the code does

When a passage says the app does something, put a claim after it:

```markdown
The pages read the site key through a helper, never an instance variable.
<!-- forty-dollar-claim: app/controllers/**/*.rb lacks "@recaptcha_site_key =" when app/controllers/sessions_controller.rb exists -->
```

The part before `when` must hold whenever the part after it does. Use `when`
to say which projects the claim is about, usually "the thing this skill builds
exists", so the template itself, which hasn't built it, skips the claim. A
claim with no `when` is checked everywhere, the template included.

A failed claim is an error. The fix is to make the code match (a bug fix) or to
change the text to describe what the code does, and **never to delete the claim
to get a clean run**. A comment is invisible when the markdown is rendered, but
a session reading the raw file sees it too, and it tells that reader the
passage is a statement about the code to verify.

### A listing: code copied from a file

A code block that copies a file, or part of one, starts with a comment naming
it:

````markdown
```ruby
# config/initializers/job_argument_logging.rb
ActiveSupport.on_load(:action_mailer) { ActionMailer::MailDeliveryJob.log_arguments = false }
```
````

In a project, `bin/check-skills` compares each such block with the file it
names and warns about lines the file doesn't contain. A launched project's
skills should point at its files rather than copy them, so the usual answer to
the warning is to replace the listing with a pointer to the file and keep only
the reasoning around it. The template's skills keep listings, because they are
recipes for files a new project hasn't written yet.

### Text about one option

When a passage applies to only one value of an option in `options.yml`, put it
under a heading that starts with that value's name: `### On Brevo: rescue only
a rejected recipient`, `### On the plain column: ...`. Text shared by every
value names none of them: "the mail provider's key", not "the Resend or Brevo
key". A project removes the sections for values it didn't take, and
`bin/check-skills` warns about any mention of their terms that is left.

A line that has to name an option the project did not take, such as a record
of why it didn't, carries `<!-- forty-dollar-allow: Resend -->` to say so.

### A new option

Add it to `options.yml` with its values, the words that mark text about each
(`terms`), and a `detect` condition for each value that the code can show.
`bin/check-skills --detect-options` prints what a checkout's code shows, which
is how a project fills in `"options"` in `.forty-dollar-rails.json` the first
time.
