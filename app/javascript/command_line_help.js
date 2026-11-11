// What the command help pane shows for a typed line, worked out in the
// browser so typing sends no request. This is a copy of
// EmpireCommands::CommandHelp (lib/empire_commands/command_help.rb), working
// from the catalog that module builds, which the play page renders as JSON
// (#command-help-catalog). The two must give the same answer for every line:
// spec/lib/empire_commands/command_help_parity_spec.rb runs both over the
// same lines and compares them, so a change to one needs the same change to
// the other.
//
// Ruby's regular expressions and String methods are matched exactly:
// `\s` and strip cover ASCII whitespace (and strip a NUL), never the Unicode
// spaces JavaScript's own \s and trim() include.

const SPACE = "[ \\t\\n\\v\\f\\r]"
const SPACES = new RegExp(`${SPACE}+`)
const STRIPPED = /^[\0\t\n\v\f\r ]+|[\0\t\n\v\f\r ]+$/g
const LEADING = /^[\0\t\n\v\f\r ]+/

// ArgumentValidator's patterns.
const SECTOR = /^(-?[0-9]+),(-?[0-9]+)$/
const SECTOR_SO_FAR = /^-?[0-9]*(,-?[0-9]*)?$/
const NUMBER = /^[0-9]+(\.[0-9]+)?$/
const NUMBER_SO_FAR = /^[0-9]*(\.[0-9]*)?$/
const SIGNED_NUMBER = /^-?[0-9]+(\.[0-9]+)?$/
const SIGNED_NUMBER_SO_FAR = /^-?[0-9]*(\.[0-9]*)?$/
const PATH = /^[a-zA-Z]+$/

export function sanctuaryMessage(word) {
  return `"${word}" works once you leave sanctuary. Type "break" to start playing.`
}

// The help for one typed line; see CommandHelp.payload for its shapes.
export function commandHelp(line, catalog, { sanctuary }) {
  const raw = String(line ?? "")
  const input = raw.replace(STRIPPED, "")
  if (input === "") return {}

  const word = input.split(SPACES)[0].toLowerCase()
  if (word === "info" || word === "help") return { info: true }

  const command = resolve(catalog, word, sanctuary ? "sanctuary" : "active")
  if (!command) return noMatch(catalog, word, sanctuary)

  return commandPayload(catalog, command, raw.replace(LEADING, ""))
}

// The command a typed word names among those visible in this standing
// ("sanctuary" or "active"): the one with that whole name, or else the only
// one whose name starts that way. Null when there is none or several.
export function resolve(catalog, word, standing) {
  if (!word || word.replace(STRIPPED, "") === "") return null

  const candidates = matchingCommands(catalog, word, standing)
  const whole = candidates.find((command) => command.name.toLowerCase() === word.toLowerCase())
  return whole || (candidates.length === 1 ? candidates[0] : null)
}

// The commands visible in this standing whose names start with `prefix`.
export function matchingCommands(catalog, prefix, standing) {
  const typed = prefix.toLowerCase()
  return catalog.commands.filter((command) => command[standing] && command.name.toLowerCase().startsWith(typed))
}

function noMatch(catalog, word, sanctuary) {
  const payload = { error: "no match" }
  if (sanctuary && !resolve(catalog, word, "sanctuary") && resolve(catalog, word, "active")) {
    payload.hint = sanctuaryMessage(word)
  }
  return payload
}

// The words typed after the command word, and whether the last of them is
// still being typed: no space after it yet, or inside a quote not yet closed.
function argumentWords(input) {
  const typed = splitWords(input).slice(1)
  const stillTyping = typed.length > 0 && (!new RegExp(`${SPACE}$`).test(input) || openQuote(input))
  return { typed, stillTyping }
}

function commandPayload(catalog, command, input) {
  const { typed, stillTyping } = argumentWords(input)
  const currentIndex = stillTyping ? typed.length - 1 : typed.length
  const [invalidIndex, problem] = firstInvalid(catalog, command, typed, stillTyping)

  const args = command.arguments.map((arg, i) => {
    const result = { ...arg }
    result.current = invalidIndex === null && i === currentIndex
    result.invalid = i === invalidIndex
    result.blocked = invalidIndex !== null && i > invalidIndex
    if (i === invalidIndex) result.problem = problem
    return result
  })

  return { command: command.name, form: command.form, manual_page: command.manual_page, arguments: args }
}

function firstInvalid(catalog, command, typed, stillTyping) {
  for (let i = 0; i < typed.length; i++) {
    const arg = command.arguments[i]
    if (!arg) break

    const complete = !(stillTyping && i === typed.length - 1)
    const [status, problem] = check(catalog.validator, arg, typed[i], complete, command.name)
    if (status === "bad") return [i, `"${typed[i]}" is not ${problem}`]
    if (arg.repeatable) break
  }
  return [null, null]
}

// The context line above the command field, for one typed line: while the
// command word is being typed, the names of the commands it could still
// become; once it names one command, that command's form; after that, while
// the current argument takes one of the catalog's value types (a designation,
// a commodity), the values it takes, or the one value the typed word names,
// with its meaning. Anything else gives "" and the line is blank. This has no
// Ruby copy: nothing on the server shows it.
export function commandContext(line, catalog, { sanctuary }) {
  const input = String(line ?? "").replace(LEADING, "")
  if (input.replace(STRIPPED, "") === "") return ""

  const standing = sanctuary ? "sanctuary" : "active"
  if (!SPACES.test(input)) {
    const word = input.toLowerCase()
    const command = resolve(catalog, word, standing)
    if (command) return command.form
    return matchingCommands(catalog, word, standing).map((match) => match.name).sort().join(" ")
  }

  const help = commandHelp(line, catalog, { sanctuary })
  const arg = help.arguments?.find((candidate) => candidate.current)
  const type = arg?.value_type && catalog.value_types[arg.value_type]
  if (!type) return ""

  const { typed, stillTyping } = argumentWords(input)
  const word = stillTyping ? typed[typed.length - 1] : ""
  const matches = word === "" ? [] : type.values.filter((value) => namesValue(type.match, word, value.value))
  if (matches.length === 1) return `${matches[0].value} ${matches[0].name}`
  return type.values.map((value) => value.value).join(" ")
}

// Whether a typed word names a value, by the value type's matching rule
// (EmpireCommands::ValueTypes).
function namesValue(match, word, value) {
  if (match === "single-character") return word === value
  if (match === "first-character") return [...word][0] === value
  return false
}

// EmpireCommands::LineWords.split: whitespace separates words except inside
// double quotes, and the quotes are dropped.
export function splitWords(line) {
  const words = []
  let word = null
  let quoted = false
  for (const char of line) {
    if (char === "\"") {
      quoted = !quoted
      word ??= ""
    } else if (!quoted && /^[ \t\n\v\f\r]$/.test(char)) {
      if (word !== null) words.push(word)
      word = null
    } else {
      word = (word ?? "") + char
    }
  }
  if (word !== null) words.push(word)
  return words
}

export function openQuote(line) {
  return (line.split("\"").length - 1) % 2 === 1
}

// ArgumentValidator.check.
function check(validator, arg, word, complete, commandName) {
  const names = arg.type === "choice" ? arg.alternatives : [arg.name]
  const kinds = names.map((name) => validator.kinds[baseName(name)] ?? null)
  if (kinds.some((kind) => kind === null)) return ["unchecked", null]

  const signed = validator.signed_number_commands.includes(commandName)
  if (kinds.some((kind) => fits(validator, kind, word, complete, signed))) return ["ok", null]

  return ["bad", [...new Set(kinds)].map((kind) => validator.expected[kind]).join(" or ")]
}

function baseName(name) {
  const afterDash = String(name).replace(/^.*-/, "")
  return afterDash.endsWith("?") ? afterDash.slice(0, -1) : afterDash
}

function fits(validator, kind, word, complete, signed) {
  switch (kind) {
    case "sector":
      return complete ? isSector(word) : SECTOR_SO_FAR.test(word)
    case "number":
      if (signed) return (complete ? SIGNED_NUMBER : SIGNED_NUMBER_SO_FAR).test(word)
      return (complete ? NUMBER : NUMBER_SO_FAR).test(word)
    case "commodity":
      return word !== "" && validator.item_letters.includes([...word][0])
    case "path":
      return PATH.test(word)
  }
  return false
}

function isSector(word) {
  const match = word.match(SECTOR)
  // BigInt, since Ruby's to_i has no size limit and a long number must not round.
  return !!match && (BigInt(match[1]) + BigInt(match[2])) % 2n === 0n
}

// The catalog the page rendered (plays/_command_help_catalog.html.erb), read
// once, and the country's standing, which turns from sanctuary to active when
// the server confirms a `break` and replaces the standing element.
let pageCatalogCache = null

export function pageCatalog() {
  pageCatalogCache ??= JSON.parse(document.getElementById("command-help-catalog")?.dataset.catalog || "null")
  return pageCatalogCache
}

export function pageStanding() {
  return document.getElementById("command-help-standing")?.dataset.sanctuary === "true" ? "sanctuary" : "active"
}

// The context line for a line typed on this page, or "" if the page has no
// catalog.
export function pageCommandContext(line) {
  const catalog = pageCatalog()
  if (!catalog) return ""

  return commandContext(line, catalog, { sanctuary: pageStanding() === "sanctuary" })
}

// The help for a line typed on this page, or null if the page has no catalog.
export function pageCommandHelp(line) {
  const catalog = pageCatalog()
  if (!catalog) return null

  return commandHelp(line, catalog, { sanctuary: pageStanding() === "sanctuary" })
}
