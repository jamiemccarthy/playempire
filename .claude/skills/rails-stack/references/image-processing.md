# Image processing with libvips

What the production image can and cannot render, and the two ruby-vips
shapes that are easy to get wrong. Every claim here was measured against
the template's own image, not inferred from documentation — the date and
method are stated with each one.

The gem-versus-OS-library split (`ruby-vips` is only the binding; the
`libvips` shared library is installed separately, and locally by hand) is
in `local-dev-troubleshooting.md` § `LoadError: cannot load such file --
vips`.

## The production image ships DejaVu fonts, and only DejaVu

`Dockerfile:19` installs `libvips` with `--no-install-recommends`, which
looks like it would leave the image with no font files at all — so that
SVG text, or `Vips::Image.text`, would render blank. It does not.
`libvips` depends on `librsvg`, which pulls `fontconfig-config`, which
pulls `fonts-dejavu-core` and `fonts-dejavu-mono`.

Measured 2026-08-28 by building the base stage (`ruby:4.0.10-slim` plus
that `apt-get install` line) and running `fc-list` inside it. Exactly
eight faces:

```
DejaVu Sans        Book, Bold
DejaVu Serif       Book, Bold
DejaVu Sans Mono   Book, Bold, Oblique, Bold Oblique
```

Text rendering therefore works with no Dockerfile change. Two things
about the shape of that set matter when writing the code:

- **No Helvetica and no Arial.** A CSS-habit stack like
  `font-family="Helvetica, Arial, sans-serif"` matches nothing in the
  container and falls through to the fontconfig default, which resolves
  to DejaVu Sans. It looks like it worked, but it is luck, and the same
  markup renders differently on a developer's Mac, where Helvetica
  exists. Name `DejaVu Sans` explicitly for anything whose output is
  compared across machines.
- **No italic for Sans or Serif.** Only Mono has an oblique face. Italic
  text is either synthesised by slanting or simply doesn't appear. Don't
  build a layout that depends on it.

A specific typeface has to be added to the Dockerfile deliberately.
Nothing fails loudly to say one is missing.

## Setting metadata needs a `mutate` block

`Vips::Image` is immutable, so metadata — `page-height`, `loop`,
`delay`, EXIF, ICC — cannot be set with a plain call on the image.
ruby-vips forwards unknown methods to libvips operations, which makes
the failure read like a broken libvips build rather than a misuse:

```ruby
image.set_type!(GObject::GINT_TYPE, "page-height", 696)
# => Vips::Error: VipsOperation: class "set_type" not found
```

The working form (ruby-vips 2.x):

```ruby
image = image.mutate do |m|
  m.set_type!(GObject::GINT_TYPE, "page-height", 696)
  m.set_type!(Vips::ARRAY_INT_TYPE, "delay", delays)
end
```

## Join frames from files, not from an array in memory

Assembling many frames into one image — an animated WebP or GIF, a
contact sheet, a sprite sheet — looks like it must cost
`frames × width × height × bands` of RAM. It doesn't, as long as each
frame is opened from disk with sequential access, because vips pulls
tiles from the files as the encoder asks for them:

```ruby
frames = paths.map { |p| Vips::Image.new_from_file(p, access: :sequential) }
strip  = Vips::Image.arrayjoin(frames, across: 1)
```

Measured 2026-08-28 with 91 frames of 1280 × 696 RGBA — 324 MB if every
frame were materialised. Peak resident memory was **55 MB above
baseline**, and the save took 0.9 s.

The corollary is the operative part: **write generated frames to temp
files and pass the paths.** An array of in-memory `Vips::Image`s defeats
the streaming entirely and will exhaust a small VM.

Two settings belong with this on any container smaller than a
workstation, since both defaults assume a workstation:

```ruby
Vips.cache_set_max_mem(50 * 1024 * 1024)   # default: 100 MB operation cache
ENV["VIPS_CONCURRENCY"] = "2"              # default: one thread per core
```
