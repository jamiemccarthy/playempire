require "open3"

# Runs a function of the play page's app/javascript/command_line_help.js under
# Node, over a list of lines, and returns its answer for each. Node needs a
# .mjs name to load the file as a module, so it runs a copy.
module CommandLineHelpJs
  MODULE_PATH = Rails.root.join("app/javascript/command_line_help.js")
  RUNNER_PATH = Rails.root.join("spec/support/javascript/command_line_help_runner.mjs")

  # cases: [{ line:, sanctuary: }]; function: "commandHelp" or "commandContext".
  def self.run(function, catalog:, cases:)
    Dir.mktmpdir do |dir|
      copy = File.join(dir, "command_line_help.mjs")
      FileUtils.cp(MODULE_PATH, copy)
      stdout, stderr, status = Open3.capture3("node", RUNNER_PATH.to_s, copy,
                                              stdin_data: { function: function, catalog: catalog, cases: cases }.to_json)
      raise "node failed: #{stderr}" unless status.success?

      JSON.parse(stdout)
    end
  end
end
