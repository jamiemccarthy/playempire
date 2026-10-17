namespace :command_table do
  desc "Generate the Empire command table from empmod.c"
  task generate: :environment do
    source_path = ENV["EMPSERVER_SOURCE"] ||
                  "/Users/jamie/Projects/empserver-docker/src/lib/player/empmod.c"
    output_path = Rails.root.join("lib/empire_commands/command_table.rb")
    # The spec regenerates the table from this copy and compares it with the
    # committed one, so the two are written together.
    fixture_path = Rails.root.join("spec/fixtures/empserver/empmod.c")

    unless File.exist?(source_path)
      abort "empmod.c not found: #{source_path}"
    end

    source = File.read(source_path)
    upstream_commit = `git -C #{File.dirname(source_path)} rev-parse HEAD 2>/dev/null`.strip
    if upstream_commit.empty?
      abort "Could not determine upstream git commit in #{File.dirname(source_path)}"
    end

    commands = EmpireCommands::EmpmodParser.new(source).parse

    content = EmpireCommands::EmpmodParser.generate_ruby(commands, upstream_commit)
    File.write(output_path, content)
    File.write(fixture_path, source)

    puts "Generated #{commands.length} commands in #{output_path}"
    puts "Upstream commit: #{upstream_commit}"
  end
end
