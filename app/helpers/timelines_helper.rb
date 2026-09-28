# Rendering for the replay timeline's world map. Unlike the live per-player
# map (MapsHelper), this draws the whole captured world for one turn: every
# sector, coloured by whether anyone owns it, with the owning country named in
# the hover tooltip. The map's own visual language is a documented open item,
# so this is deliberately a plain ownership chart, not a finished cartography.
module TimelinesHelper
  # The grid rows and columns over the captured world's extent, in the same
  # top-to-bottom, left-to-right order the view renders, plus the row and
  # column coordinates so each cell can be named in its tooltip.
  def timeline_grid(sects)
    return [ [], [], [] ] if sects.empty?

    by_xy = sects.index_by { |sect| [ sect["xloc"], sect["yloc"] ] }
    xs = sects.map { |sect| sect["xloc"] }
    ys = sects.map { |sect| sect["yloc"] }

    grid = (ys.min..ys.max).map do |y|
      (xs.min..xs.max).map { |x| by_xy[[ x, y ]] }
    end
    [ (xs.min..xs.max).to_a, (ys.min..ys.max).to_a, grid ]
  end

  # A cnum → country-name map from a reconstructed `nat` table, to name the
  # owner of each sector.
  def timeline_owner_names(state)
    Array(state["nat"]).to_h { |nat| [ nat["cnum"], nat["cname"] ] }
  end

  # Inhabited vs unclaimed. One colour for "someone owns this" is honest for a
  # chart that does not yet distinguish countries; the tooltip names which.
  def timeline_cell_class(sect)
    owned = sect && sect["owner"].to_i > 0
    owned ? "pe-map__cell--own" : "pe-map__cell--empty"
  end

  def timeline_cell_tooltip(sect, x, y, owners)
    return "(#{x}, #{y})" if sect.nil?

    owner = owners[sect["owner"].to_i]
    lines = [ "(#{x}, #{y})" ]
    lines << (owner ? "owned by #{owner}" : "unclaimed")
    lines << "effic #{sect['effic']}%" if sect.key?("effic")
    lines.join("\n")
  end
end
