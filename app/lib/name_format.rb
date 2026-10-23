# [T] The shape shared by display names and country names (D-70): ASCII
# letters and digits, in words separated by single spaces, starting with a
# letter, at most MAX_LENGTH characters.
#
# MAX_LENGTH is Empire's own: it stores a country name in char[20] and refuses
# one of 20 or more (check_nat_name, src/lib/subs/natsub.c). The first
# character is a letter because any command taking a country reads an
# argument that starts with a digit as a country number (natargp,
# src/lib/subs/natarg.c), so a name like "7 Seas" could never be typed.
#
# `normalize` squishes what a player typed, so stray spaces are tidied rather
# than refused. A name with a space reaches Empire in double quotes, which
# Empire's `parse()` (src/lib/gen/parse.c) strips, so it arrives as one
# argument; the pattern allows no quote of its own to break out of them.
module NameFormat
  MAX_LENGTH = 19
  PATTERN = /\A[A-Za-z][A-Za-z0-9]*(?: [A-Za-z0-9]+)*\z/
  MESSAGE = "must start with a letter and may use only letters, digits and single spaces"

  # The browser-side check on a form field. It allows any spacing, which
  # `normalize` then tidies on the server.
  HTML_PATTERN = " *[A-Za-z][A-Za-z0-9 ]*"

  def self.normalize(name) = name.to_s.squish
end
