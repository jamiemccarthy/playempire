// Runs command_line_help.js over a list of lines for
// spec/lib/empire_commands/command_help_parity_spec.rb.
//
//   node command_line_help_runner.mjs <path to a copy of the module ending .mjs>
//
// Reads {catalog, cases: [{line, sanctuary}]} as JSON on stdin and writes the
// answer for each case, in order, as a JSON array on stdout.
import { readFileSync } from "node:fs"
import { pathToFileURL } from "node:url"

const { commandHelp } = await import(pathToFileURL(process.argv[2]).href)
const { catalog, cases } = JSON.parse(readFileSync(0, "utf8"))
const answers = cases.map(({ line, sanctuary }) => commandHelp(line, catalog, { sanctuary }))
process.stdout.write(JSON.stringify(answers))
