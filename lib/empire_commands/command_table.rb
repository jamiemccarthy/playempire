# frozen_string_literal: true

require "json"

module EmpireCommands
  # Every command the Empire server has: its name, the line that shows how to
  # type it (form), what it costs in BTUs, and what a country needs before it
  # can use it (permit_bits).
  #
  # The list comes from Empire's own source, which is under the GPL, so it is
  # not kept in this repository (D-2). `bin/rails command_table:generate` reads
  # it from the empserver-docker repository and writes PATH. bin/setup, CI and
  # the Dockerfile each run that.
  module CommandTable
    PATH = File.expand_path("../../config/empire/command_table.json", __dir__)

    Command = Struct.new(:name, :form, :cost, :c_modifier, :permit_bits, keyword_init: true)

    unless File.exist?(PATH)
      raise LoadError, "#{PATH} is missing. Run `bin/rails command_table:generate` to make it."
    end

    data = JSON.parse(File.read(PATH), symbolize_names: true)

    # The empserver-docker commit the list was read from.
    SOURCE_COMMIT = data.fetch(:commit).freeze

    # In Empire's order, which decides nothing but the order they are listed in.
    ALL = data.fetch(:commands).map do |command|
      Command.new(**command, permit_bits: command.fetch(:permit_bits).map(&:to_sym).freeze).freeze
    end.freeze
  end
end
