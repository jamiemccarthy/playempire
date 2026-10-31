# frozen_string_literal: true

require_relative "command_table"

module EmpireCommands
  # Maps each placeholder type used in Empire command form strings to a
  # plain-English description and a manual page link. A plain Ruby module
  # with no Rails dependency.
  #
  # Placeholders are extracted from angle-bracket groups (<...>) in the
  # command table's form strings. Choices (<A|B|C>) are split into their
  # alternatives, and qualified names (ap-SECT) are reduced to their base
  # type (SECT). Quoted literals ("build") are unquoted. The ? suffix on
  # yes/no flags (airburst?) is stripped.
  module Glossary
    # Normalize a raw placeholder name to its glossary key.
    # Strips quotes, takes the part after the last dash, and removes a
    # trailing question mark.
    def self.normalize(name)
      name = name.to_s.strip
      if name.start_with?('"') && name.end_with?('"') && name.length > 1
        name = name[1..-2]
      end
      name = name.split("-").last
      name = name.chomp("?")
      name
    end

    # Extract every distinct placeholder name from the command table.
    # Returns a sorted array of normalized names.
    def self.all_placeholders
      set = {}
      CommandTable::ALL.each do |cmd|
        first_line = cmd.form.split("\n").first
        first_line.scan(/<([^>]+)>/) do |match|
          content = match[0]
          content.split("|").each do |part|
            name = normalize(part)
            set[name] = true unless name.empty?
          end
        end
      end
      set.keys.sort
    end

    # Look up the glossary entry for a placeholder name (raw or normalized).
    # Raises KeyError if no entry exists.
    def self.for(name)
      GLOSSES.fetch(normalize(name))
    end

    # Returns true if a glossary entry exists for the given name.
    def self.has?(name)
      GLOSSES.key?(normalize(name))
    end

    # Returns the set of manual page names referenced by glossary entries.
    def self.referenced_manual_pages
      GLOSSES.values.filter_map { |g| g[:manual_page] }.uniq.sort
    end

    GLOSSES = {
      # ── Sector coordinates ──────────────────────────────────────────
      "SECT" => { description: "A single sector coordinate, like 0,0 or -5,3.", manual_page: "syntax" },
      "SECTS" => { description: "One or more sector coordinates, like 0,0 or -5,3.", manual_page: "syntax" },
      "SECTOR" => { description: "A sector coordinate.", manual_page: "syntax" },
      "sector" => { description: "A sector coordinate.", manual_page: "syntax" },
      "DISTSECT" => { description: "A distribution target sector coordinate.", manual_page: "distribute" },
      "des" => { description: "A designation character for a sector.", manual_page: "sharebmap" },

      # ── Commodities ─────────────────────────────────────────────────
      "COMM" => { description: "A commodity letter: c (civilians), m (military), f (food), g (guns), etc.", manual_page: "commodity" },
      "COM" => { description: "A commodity letter, as used by fly.", manual_page: "commodity" },

      # ── Numbers ─────────────────────────────────────────────────────
      "NUM" => { description: "A number.", manual_page: nil },
      "NUMBER" => { description: "A number.", manual_page: nil },
      "number" => { description: "A number.", manual_page: nil },
      "NUMBER OF COUNTRIES" => { description: "A number of countries to include in a power report.", manual_page: "power" },
      "AMOUNT" => { description: "An amount, such as the amount of work to assign.", manual_page: "work" },
      "MOB" => { description: "A mobility value.", manual_page: "mobility" },
      "LOT#" => { description: "A market lot number.", manual_page: "market" },
      "lot #" => { description: "A market lot number.", manual_page: "reset" },
      "PRICE" => { description: "A price for a market item.", manual_page: "market" },
      "price" => { description: "A price value (0 for no price).", manual_page: "reset" },
      "BID/UNIT" => { description: "A bid price per unit.", manual_page: "buy" },
      "IRATE" => { description: "An interest rate for a loan.", manual_page: "offer" },
      "DAYS" => { description: "A number of days.", manual_page: nil },
      "days" => { description: "A number of days.", manual_page: nil },
      "retreat%" => { description: "A retreat threshold percentage.", manual_page: "retreat" },

      # ── Ships ───────────────────────────────────────────────────────
      "SHIP" => { description: "A single ship number.", manual_page: "ship" },
      "SHIPS" => { description: "One or more ship numbers.", manual_page: "ship" },
      "FLEET" => { description: "A fleet number.", manual_page: "ship" },

      # ── Planes ──────────────────────────────────────────────────────
      "PLANE" => { description: "A single plane number.", manual_page: "plane" },
      "PLANES" => { description: "One or more plane numbers.", manual_page: "plane" },
      "WING" => { description: "A wing number.", manual_page: "plane" },

      # ── Land units ──────────────────────────────────────────────────
      "UNITS" => { description: "One or more land unit numbers.", manual_page: "land-units" },
      "UNIT" => { description: "A single land unit number.", manual_page: "land-units" },
      "ARMY" => { description: "An army number.", manual_page: "army" },
      "LAND" => { description: "A land unit number.", manual_page: "land-units" },
      "LAND UNIT" => { description: "A land unit designation.", manual_page: "land-units" },
      "LAND UNITS" => { description: "One or more land unit numbers.", manual_page: "land-units" },
      "LANDS" => { description: "One or more land unit numbers.", manual_page: "land-units" },

      # ── Nukes ───────────────────────────────────────────────────────
      "NUKE" => { description: "A single nuke number.", manual_page: "nuke" },
      "NUKES" => { description: "One or more nuke numbers.", manual_page: "nuke" },
      "STOCKPILE" => { description: "A stockpile number.", manual_page: "stockpile" },

      # ── Countries ───────────────────────────────────────────────────
      "NAT" => { description: "A country number or name. A name with a space goes in double quotes, such as \"New Sylvania\".", manual_page: "country" },
      "NATS" => { description: "One or more country numbers or names. A name with a space goes in double quotes, such as \"New Sylvania\".", manual_page: "country" },
      "COUNTRY" => { description: "A country name or number. A name with a space goes in double quotes, such as \"New Sylvania\".", manual_page: "country" },
      "country" => { description: "A country name or number (used with change or power).", manual_page: "country" },
      "CNUM/CNAME" => { description: "A country number or name. A name with a space goes in double quotes, such as \"New Sylvania\".", manual_page: "country" },
      "REP" => { description: "A representative password.", manual_page: nil },
      "representative" => { description: "The representative role, used with change.", manual_page: "change" },

      # ── Paths and directions ────────────────────────────────────────
      "PATH" => { description: "A path of direction letters, like yujnbgh.", manual_page: "move" },
      "DESTINATION" => { description: "A destination sector coordinate.", manual_page: "move" },
      "DEST" => { description: "A destination sector for a delivery or purchase.", manual_page: "buy" },
      "DIR" => { description: "A direction letter (y, u, j, n, b, h, g).", manual_page: nil },
      "dir" => { description: "A direction or build direction.", manual_page: nil },

      # ── Names and strings ───────────────────────────────────────────
      "NAME" => { description: "A name (up to 19 characters).", manual_page: nil },
      "topic" => { description: "A help or info topic name.", manual_page: "info" },
      "string" => { description: "An arbitrary text string.", manual_page: nil },
      "message" => { description: "A text message to send.", manual_page: nil },
      "INPUT FILE" => { description: "A file path to execute commands from.", manual_page: "execute" },

      # ── Economy and loans ───────────────────────────────────────────
      "LOAN" => { description: "A loan number.", manual_page: "consider" },
      "LOANS" => { description: "One or more loan numbers.", manual_page: "ledger" },
      "loan" => { description: "A loan number.", manual_page: "offer" },

      # ── Types and selectors ─────────────────────────────────────────
      "TYPE" => { description: "A type selector, command-specific.", manual_page: nil },
      "type" => { description: "A type name, command-specific.", manual_page: nil },
      "THRESH" => { description: "A threshold value for delivery.", manual_page: "deliver" },
      "SELECTOR" => { description: "A survey selector expression.", manual_page: "selector" },
      "FIELD" => { description: "A field name to display.", manual_page: "territory" },
      "fields" => { description: "Field names to include in a dump.", manual_page: "dump" },
      "KEY" => { description: "A field key to edit.", manual_page: "edit" },
      "VALUE" => { description: "A field value to set.", manual_page: "edit" },
      "RECORDS" => { description: "Record IDs to dump.", manual_page: "xdump" },
      "STATUS" => { description: "A status value for a country entry.", manual_page: nil },

      # ── Technology ──────────────────────────────────────────────────
      "tech" => { description: "A technology level.", manual_page: "technology" },

      # ── Range and radius ────────────────────────────────────────────
      "range" => { description: "A range value for planes.", manual_page: "range" },
      "radius" => { description: "A search radius for a mission.", manual_page: "mission" },

      # ── Mission ─────────────────────────────────────────────────────
      "mission type" => { description: "A mission type identifier.", manual_page: "mission" },
      "op sect" => { description: "An operation sector for a mission.", manual_page: "mission" },

      # ── Time ────────────────────────────────────────────────────────
      "minutes" => { description: "A number of minutes until shutdown.", manual_page: "shutdown" },
      "disable update" => { description: "A yes/no flag for whether to disable the update.", manual_page: "shutdown" },

      # ── Yes/no flags (from ? suffix) ────────────────────────────────
      "airburst" => { description: "A yes/no flag: detonate as an airburst.", manual_page: "arm" },
      "forts" => { description: "A yes/no flag: use fortifications in combat.", manual_page: "attack" },
      "ships" => { description: "A yes/no flag: use ships in combat.", manual_page: "attack" },
      "arty" => { description: "A yes/no flag: use artillery in combat.", manual_page: "attack" },
      "planes" => { description: "A yes/no flag: use planes in combat.", manual_page: "attack" },
      "brief" => { description: "A yes/no flag: show brief output.", manual_page: "sonar" },
      "sure" => { description: "A yes/no flag: confirm without prompting.", manual_page: "build" },
      "reserve" => { description: "A yes/no flag: include active reserves.", manual_page: "demobilize" },

      # ── Quoted literal choices (from show, power, turn, etc.) ───────
      "build" => { description: "The show build option (display build costs).", manual_page: "show" },
      "stats" => { description: "The show stats option (display statistics).", manual_page: "show" },
      "cap" => { description: "The show cap option (display capacity).", manual_page: "show" },
      "all" => { description: "All of the available set (all commodities, all countries, etc.).", manual_page: nil },
      "mess" => { description: "The turn mess option (message mode).", manual_page: "turn" },
      "on" => { description: "Turn a toggle on.", manual_page: "toggle" },
      "off" => { description: "Turn a toggle off.", manual_page: "toggle" },
      "new" => { description: "Display new power estimates.", manual_page: "power" },
      "update" => { description: "Display updated power estimates.", manual_page: "power" },

      # ── Diplomatic relation choices ─────────────────────────────────
      "friend" => { description: "Set diplomatic relation to friendly.", manual_page: "declare" },
      "neut" => { description: "Set diplomatic relation to neutral.", manual_page: "declare" },
      "hos" => { description: "Set diplomatic relation to hostile.", manual_page: "declare" },
      "war" => { description: "Set diplomatic relation to war.", manual_page: "declare" },

      # ── Loan action choices ─────────────────────────────────────────
      "acc" => { description: "Accept a loan.", manual_page: "consider" },
      "decl" => { description: "Decline a loan.", manual_page: "consider" },
      "post" => { description: "Postpone a loan decision.", manual_page: "consider" },

      # ── Reject action choices ───────────────────────────────────────
      "accept" => { description: "Accept a category of communication.", manual_page: "reject" },
      "reject" => { description: "Reject a category of communication.", manual_page: "reject" },
      "announcements" => { description: "The announcements communication category.", manual_page: "reject" },
      "mail" => { description: "The mail communication category.", manual_page: "reject" },
      "loans" => { description: "The loans communication category.", manual_page: "reject" },

      # ── Bombing type choices ────────────────────────────────────────
      "pin" => { description: "A pin-point bombing type.", manual_page: "bomb" },
      "strat" => { description: "A strategic bombing type.", manual_page: "bomb" },

      # ── Improvement type choices ────────────────────────────────────
      "road" => { description: "Improve roads.", manual_page: "improve" },
      "rail" => { description: "Improve railways.", manual_page: "improve" },
      "defense" => { description: "Improve sector defense.", manual_page: "improve" },

      # ── Satellite view choices ──────────────────────────────────────
      "se" => { description: "A satellite sector view.", manual_page: "satellite" },
      "sh" => { description: "A satellite ship view.", manual_page: "satellite" },

      # ── Zdone choices ───────────────────────────────────────────────
      "y" => { description: "Yes: mark ready for update.", manual_page: "zdone" },
      "n" => { description: "No: not ready for update.", manual_page: "zdone" },

      # ── Build/upgrade/scrap/edit type letters ───────────────────────
      "s" => { description: "A type letter: ship (in build, scrap, upgrade) or a map display option.", manual_page: "build" },
      "l" => { description: "A type letter: land unit (in build, scrap, upgrade) or a map display option.", manual_page: "build" },
      "b" => { description: "A build type letter: bridge, or a retreat option.", manual_page: "build" },
      "p" => { description: "A type letter: plane (in build, scrap, upgrade) or a map display option.", manual_page: "build" },
      "t" => { description: "A build type letter: tower, or a map display option.", manual_page: "build" },
      # explore <c|m> and shoot <c|u> are the commands whose first choice is c.
      "c" => { description: "Which people: c civilians, or m military (explore) or u uncompensated workers (shoot).",
               manual_page: "commodity" },
      "u" => { description: "An edit type letter: land units.", manual_page: "edit" },
      "d" => { description: "A direction or retreat option letter.", manual_page: nil },
      "m" => { description: "A commodity letter (military) or explore mode.", manual_page: "commodity" },
      "i" => { description: "A retreat interception option letter.", manual_page: "retreat" },
      "h" => { description: "A retreat option or map display letter.", manual_page: "retreat" },

      # ── Special characters in choices ───────────────────────────────
      "." => { description: "The current sector (used in distribute).", manual_page: "distribute" },
      "0" => { description: "Zero (reset price to zero).", manual_page: "reset" },
      "~" => { description: "The home country (used in origin).", manual_page: "origin" },

      # ── Load/unload/transport type choices ──────────────────────────
      "land" => { description: "Load or unload land units.", manual_page: "load" },
      "plane" => { description: "Load or unload planes.", manual_page: "load" },
      "nuke" => { description: "Transport nukes.", manual_page: "transport" }
    }.freeze
  end
end
