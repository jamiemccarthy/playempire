namespace :empire_files do
  # Doesn't depend on :environment: the app doesn't boot without these files.
  desc "Make the files that come from Empire's source, from the empserver-docker repository"
  task :generate do
    require Rails.root.join("game_containers/lib/game_containers").to_s
    require Rails.root.join("lib/empire_files").to_s

    # The commit the games' server image is built from, so what the site says
    # always matches the server players reach.
    commit = GameContainers::Docker::PRODUCTION_IMAGE[/:sha-(\h{40})\z/, 1]
    abort "No commit in GameContainers::Docker::PRODUCTION_IMAGE" unless commit

    puts "From empserver-docker #{commit[0, 8]}:"
    EmpireFiles.generate(root: Rails.root.to_s, commit: commit) { |line| puts "  #{line}" }
  end
end
