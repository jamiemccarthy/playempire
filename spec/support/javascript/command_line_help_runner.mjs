// Runs one function of command_line_help.js over a list of lines, for
// spec/lib/empire_commands/command_help_parity_spec.rb and
// spec/javascript/command_context_spec.rb.
//
//   node command_line_help_runner.mjs <path to a copy of the module ending .mjs>
//
// Reads {function, catalog, cases: [{line, sanctuary}]} as JSON on stdin,
// where function is "commandHelp" (the default) or "commandContext", and
// writes the answer for each case, in order, as a JSON array on stdout.
import { readFileSync } from "node:fs"
import { pathToFileURL } from "node:url"

const module = await import(pathToFileURL(process.argv[2]).href)
const { function: name = "commandHelp", catalog, cases } = JSON.parse(readFileSync(0, "utf8"))
const run = module[name]
if (!["commandHelp", "commandContext"].includes(name)) throw new Error(`unknown function ${name}`)

const answers = cases.map(({ line, sanctuary }) => run(line, catalog, { sanctuary }))
process.stdout.write(JSON.stringify(answers))
