# Draws a WorldPicture as SVG for a page (world_maps/_map).
module WorldMapsHelper
  HEX_POINTS = WorldPicture::HEX.map { |point| point.join(",") }.join(" ").freeze

  UNIT_PATHS = WorldPicture::UNIT_SHAPES.transform_values do |polygons|
    polygons.map { |points| "M#{points.map { |point| point.join(' ') }.join('L')}Z" }.join
  end.freeze

  # The data the map's hover text and the replay need about each country.
  def world_map_countries(picture)
    picture.countries.to_h { |country| [ country.number, { name: country.name, color: country.color } ] }
  end

  def world_map_sector(sector)
    color = WorldPicture.color(sector.owner) if sector.owner.positive?
    tag.g(class: "pe-world__sector", transform: "translate(#{sector.left} #{sector.top})",
          style: "--pe-level:#{sector.level}%",
          data: { x: sector.x, y: sector.y, glyph: sector.glyph, owner: sector.owner, effic: sector.efficiency, color: color }) do
      tag.use(href: "#pe-world-hex") + tag.text(sector.glyph)
    end
  end

  def world_map_unit(unit)
    tag.use(href: "#pe-world-#{unit.kind}", x: unit.left, y: unit.top, class: "pe-world__unit",
            data: { color: WorldPicture.color(unit.owner) })
  end

  def world_map_name(name)
    tag.text(name.text, x: name.left, y: name.top, class: "pe-world__name", data: { color: WorldPicture.color(name.owner) })
  end
end
