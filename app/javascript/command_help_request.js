// The one place the play page asks the command help endpoint about the line
// being typed. Two controllers want the same reply for the same text: the
// map asks on every keystroke, to know whether a click should fill in a
// sector and where the path argument starts (map_interaction_controller.js);
// the help pane asks once typing pauses (command_help_controller.js). Asking
// here means one request per text, whichever controller asks first.
//
// Only the latest text's reply is kept, and only for REUSE_MS. The reply can
// change when the country does (`break` ends the sanctuary hint), so an old
// reply for text typed again later is fetched afresh.
const REUSE_MS = 5000

let latest = null

export function fetchCommandHelp(url, text) {
  const now = Date.now()
  if (latest && latest.url === url && latest.text === text && now - latest.at < REUSE_MS) {
    return latest.reply
  }

  const request = new URL(url, window.location.origin)
  request.searchParams.set("input", text)
  const reply = fetch(request, { headers: { "Accept": "application/json" } }).then((response) => response.json())
  const entry = { url, text, at: now, reply }
  latest = entry
  // A failed request isn't kept, so the next ask tries again.
  reply.catch(() => { if (latest === entry) latest = null })
  return reply
}
