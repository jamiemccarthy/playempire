# A Catalog runner backed by real `xdump` output captured from the dev
# server (spec/fixtures/empire/xdump/), instead of a live Session. The tables
# that hold Empire's own text and figures are made up in the same layout:
# sect_chr (with the real numbers, names and map characters of the sector types
# specs use), ship_chr, news_chr and page_headings (D-2). Routes are
# keyed by the exact command Catalog issues, so a Catalog bug that asks for
# something unexpected fails loudly rather than silently reading the wrong
# fixture.
class FixtureXdumpRunner
  FIXTURE_DIR = File.expand_path("../../fixtures/empire/xdump", __dir__)

  ROUTES = {
    "xdump table *" => "table.txt",
    "xdump meta meta" => "meta_meta.txt",
    "xdump 36 *" => "meta_type.txt",
    "xdump 35 *" => "meta_flags.txt",
    "xdump nation-flags *" => "nation_flags.txt",
    "xdump meta nation-flags" => "meta_nation_flags.txt",
    "xdump meta sect" => "meta_sect.txt",
    "xdump meta sect-chr" => "meta_sect_chr.txt",
    "xdump sect-chr *" => "sect_chr.txt",
    "xdump sect-chr-flags *" => "sect_chr_flags.txt",
    "xdump meta nat" => "meta_nat.txt",
    "xdump nat *" => "nat.txt",
    "xdump meta nation-status" => "meta_nation_status.txt",
    "xdump nation-status *" => "nation_status.txt",
    "xdump meta country" => "meta_country.txt",
    "xdump country *" => "country.txt",
    "xdump meta relat" => "meta_relat.txt",
    "xdump relat *" => "relat.txt",
    "xdump meta nation-relationships" => "meta_nation_relationships.txt",
    "xdump nation-relationships *" => "nation_relationships.txt",
    "xdump meta plague-stages" => "meta_plague_stages.txt",
    "xdump plague-stages *" => "plague_stages.txt",
    "xdump meta product" => "meta_product.txt",
    "xdump meta sector-navigation" => "meta_sector_navigation.txt",
    "xdump sector-navigation *" => "sector_navigation.txt",
    "xdump meta packing" => "meta_packing.txt",
    "xdump packing *" => "packing.txt",
    "xdump meta ship" => "meta_ship.txt",
    "xdump ship *" => "ship.txt",
    "xdump meta plane" => "meta_plane.txt",
    "xdump plane *" => "plane.txt",
    "xdump meta land" => "meta_land.txt",
    "xdump land *" => "land.txt",
    "xdump meta nuke" => "meta_nuke.txt",
    "xdump nuke *" => "nuke.txt"
  }.freeze

  def call(command)
    file = ROUTES.fetch(command) { raise "FixtureXdumpRunner: no fixture routed for #{command.inspect}" }
    File.read(File.join(FIXTURE_DIR, file))
  end
end
