import { Controller } from "@hotwired/stimulus"

// The sector table (R-99). The rows are already on the page, rendered from the
// map's own read; sorting and filtering only reorder and hide them, and make
// no request. The map pane is replaced on every refresh, so the chosen sort
// and filter are kept in sessionStorage and re-applied when the table connects.
const STORAGE_KEY = "sector-table"

export default class extends Controller {
  static targets = ["body", "filter"]

  connect() {
    const saved = this.load()
    if (saved.filter) this.filterTarget.value = saved.filter
    if (saved.key) this.applySort(saved.key, saved.kind, saved.descending)
    this.applyFilter()
  }

  sort(event) {
    const { key, kind } = event.params
    const th = event.currentTarget.closest("th")
    // First click on a heading sorts descending; each click after flips it.
    const descending = th.getAttribute("aria-sort") !== "descending"
    this.applySort(key, kind, descending)
    this.save({ key, kind, descending, filter: this.filterTarget.value })
  }

  filter() {
    this.applyFilter()
    this.save({ ...this.load(), filter: this.filterTarget.value })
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
      const owns = th.querySelector(`[data-sector-table-key-param="${key}"]`)
      th.setAttribute("aria-sort", owns ? (descending ? "descending" : "ascending") : "none")
    }
  }

  applyFilter() {
    const words = this.filterTarget.value.toLowerCase().split(/\s+/).filter(Boolean)
    for (const row of this.bodyTarget.rows) {
      const haystack = row.dataset.search.toLowerCase()
      row.hidden = !words.every((word) => haystack.includes(word))
    }
  }

  load() {
    try {
      return JSON.parse(sessionStorage.getItem(STORAGE_KEY)) || {}
    } catch (_error) {
      return {}
    }
  }

  save(state) {
    try {
      sessionStorage.setItem(STORAGE_KEY, JSON.stringify(state))
    } catch (_error) {
      // Storage unavailable: the choice just won't survive a refresh.
    }
  }
}
