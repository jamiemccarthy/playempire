---
name: view-dev-app
description: Look at the running development app in a headless browser, signed in as a real user from the development database, and save screenshots, rendered HTML, and page text. Load when asked to run, open, view, or screenshot the app; to check how a page looks or behaves with the developer's own data rather than spec fixtures; or to confirm a UI change works in the real app, not just in tests. Covers checking the dev server is up, signing in without a password, what not to touch on the developer's account, and who may read the screenshots.
---

# Looking at the running dev app

System specs run against factory data. Some UI work can only be judged
against the developer's real development database: a busy page, a long list,
whatever the developer is looking at. `scripts/look.rb` drives headless Chrome
against the dev server, optionally signed in as a chosen user, and saves what
each page rendered.

## Before running it

1. **This app's dev server must be running.** Its port is the `PORT` fallback
   in `config/puma.rb` (3000 in older forks), and the script uses it by
   default. Other projects on the machine may hold the same port; the script
   refuses a server that was started from a different directory, since signing
   in there would create the session here and send its cookie to the other
   app. If this app isn't running, and the user asked to see it, start
   `bin/dev` in the background and stop it afterwards (the `rails-stack`
   skill's `references/local-dev-troubleshooting.md` § "Dev server won't die"
   covers stopping it). If another project holds the port, run
   this one on a free port (`bin/rails server -p <port>`) and pass
   `BASE_URL=http://localhost:<port>`. Don't open a desktop browser.
2. **Ask which account to sign in as**, unless the user already said. Never
   assume the first user. Signing in is optional — without `AS_USER` the
   script stays signed out.
3. **Signing in needs the `rails-authentication` design**: a `Session` model
   belonging to `User`, found through `cookies.signed[:session_id]`. Users
   are found through `EmailAddress.lookup`, since this app keeps addresses
   encrypted in their own table rather than in a `users` column. A fork that hasn't built auth yet can
   only run signed out, and the script says so.

## Running it

```bash
AS_USER=dev@example.com WAIT_FOR=".map" \
  bin/rails runner .claude/skills/view-dev-app/scripts/look.rb OUT_DIR /games/1/play /settings
```

- Put `OUT_DIR` in the scratchpad directory, or under `tmp/`. Not in the repo.
- `WAIT_FOR` is a CSS selector that exists only once the page has finished
  loading, such as the content of a lazy turbo-frame. Use it rather than
  adding a `sleep`: a lazy frame can sit at its placeholder for a while.
- The script also takes `BASE_URL` (default `http://localhost:` plus the port
  in `config/puma.rb`) and
  `WINDOW` (default `1400x1000`).

For each path it saves `NN-path.png` and `NN-path.html`, and prints the URL it
landed on (a redirect to the sign-in page means the sign-in didn't take), the
page title, and the first 40 lines of visible text.

To click, type, or open a modal before capturing, copy the script to the
scratchpad and add Capybara calls between `visit` and `save_screenshot`. Scope
finders to the element you mean: a page with several `<dialog>`s makes a bare
`find("dialog")` ambiguous.

If you have to kill a run that hangs, check afterwards for a headless Chrome it
left behind; on macOS one stops the developer's own Chrome from opening. See
the `rails-stack` skill's `references/local-dev-troubleshooting.md` § "Your
own Chrome won't open after a test run was interrupted".

## Reading the results

**Only an Anthropic model that accepts images (Sonnet, Opus, Fable) may Read
the `.png` files.** Many other providers reject image input, and a rejected
image can leave the session unable to accept any further commands. If you are
not certain you are such a model, don't read the images. Work from the
printed text and grep the saved `.html` instead.

Never `open` a screenshot; that launches a desktop app.

## Rules while signed in

- **It is a real sign-in on the developer's account.** The script creates a
  `Session` row marked `view-dev-app script` in its user agent, deletes it
  when it finishes, and deletes any left by an interrupted run when it
  starts.
- **Don't change the developer's data** unless they asked: no form
  submissions, no sending, no deleting. Typing into a field to exercise
  client-side behavior (a preview, a help pane) without submitting is fine.
- **Don't copy the cookie value anywhere.** While the session exists, it is a
  working credential for that account on the dev server.
