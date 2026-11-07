import { Controller } from "@hotwired/stimulus"

// A table that sorts by clicking its headings: the sector table (R-99) and the
// Nation pane's ship table. The rows are already on the page; sorting only
// reorders them, and makes no request. Each cell carries its sort value in a
// `data-sort-<key>` attribute. The pane holding the table is replaced on
// every refresh, so the chosen sort is kept in sessionStorage under the
// table's own storage key and re-applied when the table connects.
export default class extends Controller {
  static targets = ["body"]
  static values = { storageKey: String }

  connect() {
    const saved = this.load()
    if (saved.key) this.applySort(saved.key, saved.kind, saved.descending)
  }

  sort(event) {
    const { key, kind } = event.params
    const th = event.currentTarget.closest("th")
    // First click on a heading sorts descending; each click after flips it.
    const descending = th.getAttribute("aria-sort") !== "descending"
    this.applySort(key, kind, descending)
    this.save({ key, kind, descending })
  }

  applySort(key, kind, descending) {
    const attr = `data-sort-${key}`
    const value = (row) => {
      const raw = row.querySelector(`[${attr}]`)?.getAttribute(attr) ?? ""
      return kind === "number" ? Number(raw) || 0 : raw
    }

    const rows = Array.from(this.bodyTarget.rows)
    rows.sort((a, b) => {
      const left = value(a)
      const right = value(b)
      const order = kind === "number" ? left - right : String(left).localeCompare(String(right))
      return descending ? -order : order
    })
    for (const row of rows) this.bodyTarget.appendChild(row)

    for (const th of this.element.querySelectorAll("th[aria-sort]")) {
      const owns = th.querySelector(`[data-sortable-table-key-param="${key}"]`)
      th.setAttribute("aria-sort", owns ? (descending ? "descending" : "ascending") : "none")
    }
  }

  load() {
    try {
      return JSON.parse(sessionStorage.getItem(this.storageKeyValue)) || {}
    } catch (_error) {
      return {}
    }
  }

  save(state) {
    try {
      sessionStorage.setItem(this.storageKeyValue, JSON.stringify(state))
    } catch (_error) {
      // Storage unavailable: the choice just won't survive a refresh.
    }
  }
}
