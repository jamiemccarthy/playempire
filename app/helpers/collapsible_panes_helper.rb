# The play page's panes a player can collapse to a bar (R-171). Which ones are
# collapsed is kept in a cookie that collapsible_panes_controller.js writes, so
# the page is drawn that way from the start.
module CollapsiblePanesHelper
  COLLAPSIBLE_PANES = { "sidebar" => "sidebar", "map" => "map", "inspector" => "sector box" }.freeze

  def collapsed_panes = cookies[:collapsed_panes].to_s.split(".") & COLLAPSIBLE_PANES.keys

  # The [-] or [+] in a pane's top-right corner. The pane's first child, so
  # that it is at the top of the bar when the pane is collapsed.
  def pane_toggle(pane)
    collapsed = collapsed_panes.include?(pane)
    name = COLLAPSIBLE_PANES.fetch(pane)
    label = "#{collapsed ? "Open" : "Collapse"} the #{name}"
    tag.button(collapsed ? "[+]" : "[-]", type: "button", class: "pe-pane-toggle", title: label, aria: { label: label },
               data: { collapsible_panes_target: "toggle", pane: pane, name: name,
                       action: "collapsible-panes#toggle" })
  end
end
