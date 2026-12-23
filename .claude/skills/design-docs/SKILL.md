---
name: design-docs
description: >
  How to read and keep current this project's design documents — docs/ONTOLOGY.md,
  CRITERIA.md, RATIONALE.md and ARCHITECTURE_LOG.md — their ID system (G-, D-, Q-, R-,
  U-, X-), their tags ([D], [P], [T], [D, unbuilt]), the `# R-n` comments that link
  specs to criteria, and how bugs and gaps are tracked as GitHub issues. Load before
  changing behavior a documented rule describes, when a spec or comment cites an ID
  like D-13 or R-42, when asked why something is built the way it is, when finding a
  bug or a missing test, and before filing or closing an issue. Casual phrasings count:
  "is this intended?", "where's the spec for this?", "log this as a bug".
---

# Reading and maintaining the design docs

The design reference for this app is four files in `docs/`. They describe the
code as it is now, and they are kept in step with it in the same change.

| File | Answers | Look here when |
|---|---|---|
| `ONTOLOGY.md` | what exists, the fields each thing carries, the rules that must always hold, each behavior as short pseudocode, the tunable numbers, the interface between Rails, the gateway and the browser | you need to know what the code is supposed to do |
| `CRITERIA.md` | how we know each rule holds, one row per rule, with its status | you're writing or looking for a spec, or checking what's untested |
| `RATIONALE.md` | why each choice was made, what else was considered, open questions, what was left out on purpose, how the system gets abused and what stops it | you're tempted to change a design choice, or someone asks "why" |
| `ARCHITECTURE_LOG.md` | what changed, when, and what it replaced, newest first | you need history; it is the only file that describes earlier states |

`docs/PROJECT_ADR.md` (hosting, CI, services) and `docs/STYLEGUIDE.md` (the
look) sit beside them and follow their own conventions.

## IDs

| Prefix | Meaning | Defined in |
|---|---|---|
| `G-n` | a goal, in priority order (lower number wins a conflict) | ONTOLOGY § 0 |
| `D-n` | a decision | RATIONALE, as `### D-n` |
| `Q-n` | an open question | RATIONALE, Open questions |
| `R-n` | a rule criterion, checked by specs | CRITERIA |
| `U-n` | something a person checks on the page | CRITERIA |
| `X-n` | an outcome only playing can tell | CRITERIA |

- **IDs never change and are never reused.** A settled question becomes a new D (the log says which Q it settled). A dropped criterion stays in CRITERIA with Instrument `retired`. New items take the next unused number.
- **Cite IDs, never section numbers**, in code comments, specs, commit messages, issues and the docs themselves. Sections move; IDs don't. Rules can also be cited by their bold name in ONTOLOGY ("the **claim country** rule").
- To find what an ID means: `grep -n 'D-13' docs/*.md`. To find everything that relies on it: `grep -rn 'D-13' app lib gateway spec docs`.

## Tags

- **[D]** decided by Jamie. Only Jamie can make something [D].
- **[P]** proposed by Claude, waiting for review. Never treat a [P] as a rule, and never promote one yourself.
- **[T]** a tunable number. The value lives in the code constant ONTOLOGY § 6 names; docs and specs refer to the constant by name, not by its value.
- **[D, unbuilt]** decided but not in the code yet. It has a `not yet covered` row in CRITERIA and usually an issue.
- **Serves:** which goal an entity or rule exists for. Something that serves nothing is a candidate for cutting.

## When you change behavior

Before changing code that a rule describes, find the rule (grep for the class
or method name in `docs/ONTOLOGY.md`) and read its RATIONALE entry.

- **If the change goes against a [D] decision, stop and ask.** Don't edit the decision to match the code, or the code to match a decision you're unsure of.
- **Otherwise, in the same change:**
  1. update the ONTOLOGY rule (and the invariant or number, if those moved);
  2. update the CRITERIA row's Expect or Instrument, and the Status section;
  3. add or adjust the spec, with its `# R-n` comment;
  4. update the RATIONALE entry if the *reason* changed;
  5. add a dated ARCHITECTURE_LOG entry if the design changed (not for a bug fix that restores documented behavior).
- **Current-state docs carry no history.** No "formerly", "used to", or before → after numbers outside the log.
- For restructuring the docs, or a larger rewrite, load the `ontology_spec` skill if this session has it (it is a personal skill, not in this repo). Without it, follow the rules above.

## Specs and `# R-n` comments

Specs stay in the ordinary Rails layout (`spec/models/`, `spec/requests/`,
`spec/gateway/` and so on); there are no per-criterion directories (D-52).

- A spec that checks a rule carries `# R-n` (or `# U-n`) alone on its own line, directly above the `describe`, `context` or `it` it labels. Label the narrowest block that wholly checks the rule.
- One labeled block checks one rule; a block inside it carries no different ID. A walkthrough that touches several rules is an integration spec and names none. Several specs may name the same row.
- Don't list spec files in CRITERIA. The comment is the link.
- An Instrument cell is exactly one of `automated`, `manual — <what a person checks>`, `not yet covered`, `retired`. Notes go in the Status section, not the cell.
- `spec/docs/criteria_coverage_spec.rb` enforces all of this: it fails when an `automated` row has no labeled spec, when a label names a row that is missing or not `automated`, when a label line carries extra text or isn't directly above a block, or when an Instrument cell isn't one of the four forms. So marking a row `automated` and adding its label happen in the same change, and so do retiring a row and removing its labels.

## GitHub issues

Bugs, coverage gaps and decided-but-unbuilt work are tracked as issues in
`jamiemccarthy/playempire`. Not in `working/` notes, TODO comments or memory.

- **File:** `gh issue create --title "..." --label bug --body-file <file>`. Labels in use: `bug`, `enhancement`, `documentation`, `security`. Describe the behavior and how to see it; put the fix direction in its own short section.
- **Cite the IDs** the issue touches (`Criteria: R-31. Decision: D-13.`), and put the issue number back where the gap is written down: CRITERIA's Status section, or a "Known gap" line in RATIONALE.
- **Write every issue as public.** Leave out secret values, server addresses, players' personal details and passages copied from Empire (D-2). An edited issue still shows its earlier wording in its history.
- **Don't file a security bug that isn't fixed yet.** Tell Jamie about it instead. Once the fix is deployed, it can have an issue like any other bug.
- **Add the `security` label** to an issue about a fixed security bug (a way in, a privilege someone shouldn't have, exposed data), or about hardening work that fixes no reported bug, alongside `bug` or `enhancement` (`--label bug --label security`).
- **Closing an issue** that filled a gap means updating that CRITERIA row (usually to `automated`), removing the issue number from the Status section and any "Known gap" line, and following the steps in "When you change behavior".
- `gh issue list`, `gh issue view <n>` to see what's open before starting related work.
