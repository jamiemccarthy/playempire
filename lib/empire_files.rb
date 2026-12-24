# frozen_string_literal: true

require "fileutils"
require "json"
require "open3"
require "tmpdir"

require_relative "empire_commands/empmod_parser"
require_relative "empire_commands/prompt_inventory"
require_relative "empire_files/sector_types"
require_relative "empire_files/ship_types"
require_relative "empire_manual/generator"

# Makes the files the app reads that come from Empire's source. Empire is under
# the GPL, so they are not kept in this repository (D-2): `bin/rails
# empire_files:generate` makes them from the public empserver-docker
# repository, and git ignores every one of PATHS. bin/setup, CI and the
# Dockerfile each run that.
#
# A plain Ruby module with no Rails dependency, because the app doesn't boot
# until the files exist.
module EmpireFiles
  REPOSITORY = "https://github.com/jamiemccarthy/empserver-docker.git"
  COPYRIGHT = "Copyright (C) 1986-2021, Dave Pare, Jeff Bailey, Thomas Ruschak, Ken Stevens, " \
              "Steve McClure, Markus Armbruster"

  # Where each one goes, relative to the app's root.
  PATHS = {
    command_table: "config/empire/command_table.json",
    prompt_questions: "config/empire/prompt_questions.json",
    ship_types: "config/empire/ship_types",
    sector_types: "config/empire/sector_types.json",
    manual: "app/views/manual/pages"
  }.freeze

  class Error < StandardError; end

  # Makes all of them under `root` from the empserver-docker commit `commit`.
  # Yields a line of text about each.
  def self.generate(root:, commit:)
    with_source(commit) do |source, committed_at|
      paths = PATHS.transform_values { |path| File.join(root, path) }

      commands = EmpireCommands::EmpmodParser.new(read(source, "src/lib/player/empmod.c")).parse
      write_json(paths[:command_table], commit, commands: commands)
      yield "#{commands.size} commands in #{PATHS[:command_table]}"

      questions = EmpireCommands::PromptInventory.questions(File.join(source, "src/lib"))
      write_json(paths[:prompt_questions], commit, questions: questions)
      yield "#{questions.size} questions in #{PATHS[:prompt_questions]}"

      File.write(paths[:ship_types], ShipTypes.from(read(source, "src/lib/global/ship.config")))
      yield "ship types in #{PATHS[:ship_types]}"

      types = SectorTypes.from(read(source, "src/lib/global/sect.config"))
      write_json(paths[:sector_types], commit, sector_types: types)
      yield "#{types.size} sector types in #{PATHS[:sector_types]}"

      pages = EmpireManual::Generator.new(
        source_dir: File.join(source, "info"), output_dir: paths[:manual],
        removals_path: File.join(root, "config/empire/manual_removals.yml"),
        commit: commit, committed_at: committed_at
      ).call
      yield "#{pages} manual pages in #{PATHS[:manual]}"
    end
  end

  # Fetches that one commit into a temporary directory, and yields the
  # directory and the commit's date.
  def self.with_source(commit)
    Dir.mktmpdir do |dir|
      git(dir, "init", "--quiet")
      git(dir, "fetch", "--quiet", "--depth", "1", REPOSITORY, commit)
      git(dir, "checkout", "--quiet", "FETCH_HEAD")
      yield dir, git(dir, "log", "-1", "--format=%cI").strip
    end
  end

  def self.git(dir, *arguments)
    output, error, status = Open3.capture3("git", "-C", dir, *arguments)
    raise Error, "git #{arguments.first} failed: #{error}" unless status.success?

    output
  end

  def self.read(source, path) = File.read(File.join(source, path), encoding: "UTF-8")

  def self.write_json(path, commit, contents)
    raise Error, "Nothing found for #{path} at #{commit}" if contents.values.any?(&:empty?)

    File.write(path, JSON.pretty_generate(
      about: "Generated from Empire's source by `bin/rails empire_files:generate`. Not to be committed.",
      license: "GPL-3.0-or-later", copyright: COPYRIGHT, repository: REPOSITORY, commit: commit, **contents
    ) + "\n")
  end

  private_class_method :git, :read, :write_json
end
