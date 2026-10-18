namespace :game do
  desc "List all games and their container status"
  task list: :environment do
    manager = ContainerManager.new
    docker_available = manager.available?
    containers = docker_available ? manager.list.index_by { |c| c[:labels]["empire.game_id"]&.to_i } : {}

    games = Game.order(:id).to_a
    if games.empty?
      puts "No games in the database."
      next
    end

    printf "%-4s %-12s %-10s %-18s %-12s %s\n",
           "ID", "Name", "Status", "Container", "Docker", "Set up"
    puts "-" * 80

    games.each do |game|
      container_name = game.container_name || "(none)"
      if docker_available && game.id
        container = containers[game.id]
        docker_status = container ? container[:status] : "not found"
      else
        docker_status = docker_available ? "not found" : "unreachable"
      end

      set_up = game.set_up? ? "yes" : "no"

      printf "%-4s %-12s %-10s %-18s %-12s %s\n",
             game.id, game.name, game.status, container_name, docker_status, set_up
    end

    puts "\nGame containers: #{manager.availability.to_s.tr('_', ' ')}"
  end

  desc "Show detailed status for a game (GAME_ID=1 or GAME_NAME=alpha)"
  task status: :environment do
    game = find_game
    manager = ContainerManager.new

    puts "Game: #{game.name} (id=#{game.id})"
    puts "Status: #{game.status}"
    puts "Set up: #{game.set_up? ? 'yes' : 'no'}"
    puts "World: #{game.world_x}x#{game.world_y}, #{game.etu_per_update} ETUs/update, #{game.blitz ? 'blitz' : 'normal'}"
    puts "Container name: #{game.container_name || '(none)'}"
    puts "Empire host: #{game.empire_host_or_default || '(not set)'}:#{game.empire_port_or_default}"
    puts "Countries: #{game.countries.count}"
    puts "Ending rule: #{game.ending_rule || '(none)'}"

    if manager.available?
      container_name = game.container_name
      if container_name
        container = manager.list.find { |c| c[:labels]["empire.game_id"] == game.id.to_s }
        if container
          puts "Docker status: #{container[:status]}"
          puts "Container ID: #{container[:id]}"
        else
          puts "Docker status: not found"
        end
      else
        puts "Docker status: no container name on game row"
      end
    else
      puts "Game containers: #{manager.availability.to_s.tr('_', ' ')}"
    end
  end

  desc "Start a game's container (GAME_ID=1 or GAME_NAME=alpha)"
  task start: :environment do
    game = find_game
    abort "Game #{game.name} has no container name" unless game.container_name

    manager = ContainerManager.new
    begin
      manager.start(container_id: game.container_name)
      puts "Started container #{game.container_name} for game #{game.name}."
    rescue ContainerManager::NotFound
      abort "Container #{game.container_name} not found."
    rescue ContainerManager::Error => e
      abort "Failed to start: #{e.message}"
    end
  end

  desc "Stop a game's container (GAME_ID=1 or GAME_NAME=alpha)"
  task stop: :environment do
    game = find_game
    abort "Game #{game.name} has no container name" unless game.container_name

    manager = ContainerManager.new
    begin
      manager.stop(container_id: game.container_name)
      puts "Stopped container #{game.container_name} for game #{game.name}."
    rescue ContainerManager::NotFound
      abort "Container #{game.container_name} not found."
    rescue ContainerManager::Error => e
      abort "Failed to stop: #{e.message}"
    end
  end

  desc "Destroy a game's container and volumes (GAME_ID=1 or GAME_NAME=alpha)"
  task destroy: :environment do
    game = find_game
    abort "Game #{game.name} has no container name" unless game.container_name

    print "This will destroy container #{game.container_name} and its volumes. Continue? [y/N] "
    abort "Cancelled." unless $stdin.gets.chomp.downcase == "y"

    manager = ContainerManager.new
    begin
      manager.destroy(container_id: game.container_name)
      game.update!(container_name: nil, empire_host: nil, empire_port: nil)
      puts "Destroyed container #{game.container_name} for game #{game.name}."
    rescue ContainerManager::NotFound
      abort "Container not found."
    rescue ContainerManager::Error => e
      abort "Failed to destroy: #{e.message}"
    end
  end

  desc "Check backup archives for every game"
  task backups: :environment do
    manager = ContainerManager.new
    docker_available = manager.available?

    games = Game.order(:id).to_a
    if games.empty?
      puts "No games in the database."
      next
    end

    printf "%-4s %-12s %-10s %-20s %-10s %s\n",
           "ID", "Name", "Status", "Newest archive", "Age", "Count"
    puts "-" * 80

    games.each do |game|
      container_name = game.container_name
      if !docker_available
        printf "%-4s %-12s %-10s %-20s %-10s %s\n",
               game.id, game.name, game.status, "(unreachable)", "-", "-"
        next
      elsif container_name.nil?
        printf "%-4s %-12s %-10s %-20s %-10s %s\n",
               game.id, game.name, game.status, "(no container)", "-", "-"
        next
      end

      archives = manager.list_archives(container_name: container_name)
      if archives.empty?
        printf "%-4s %-12s %-10s %-20s %-10s %s\n",
               game.id, game.name, game.status, "(none)", "-", "0"
      else
        newest = archives.first
        age = newest[:timestamp] ? time_ago(newest[:timestamp]) : "?"
        printf "%-4s %-12s %-10s %-20s %-10s %d\n",
               game.id, game.name, game.status, newest[:name], age, archives.size
      end
    end

    puts "\nGame containers: #{manager.availability.to_s.tr('_', ' ')}"
  end

  desc "Check for drift between games and Docker containers"
  task reconcile: :environment do
    manager = ContainerManager.new
    unless manager.available?
      abort "Game containers: #{manager.availability.to_s.tr('_', ' ')}"
    end

    reconciler = GameReconciler.new(container_lister: manager)
    drift = reconciler.call

    if drift.empty?
      puts "No drift detected. All games match their containers."
    else
      puts "Drift detected (#{drift.count} issue#{drift.count == 1 ? '' : 's'}):"
      puts
      drift.each do |entry|
        puts "  [#{entry.kind}] #{entry.detail}"
      end
    end
  end

  desc "Report command journal sizes and growth (GAME_ID=1 or GAME_NAME=alpha)"
  task journal: :environment do
    game = find_game
    commands = Command.where(game: game).order(:issued_at)

    if commands.empty?
      puts "No commands recorded for game #{game.name}."
      next
    end

    output_bytes = commands.sum { |c| c.output.bytesize }
    command_bytes = commands.sum { |c| c.command.bytesize }
    total_bytes = output_bytes + command_bytes
    uncompressed = commands.sum { |c| c.parsed_output.to_json.bytesize }
    turns = commands.where.not(turn: nil).pluck(:turn)

    puts "Game: #{game.name}"
    puts "Commands: #{commands.count} (#{commands.intercepted.count} intercepted)"
    puts "Countries: #{commands.distinct.count(:country_id)}"
    puts "Turns: #{turns.minmax.join('–')}" unless turns.empty?
    puts
    puts "Total stored: #{ActiveSupport::NumberHelper.number_to_human_size(total_bytes)}"
    puts "  output (gzipped): #{ActiveSupport::NumberHelper.number_to_human_size(output_bytes)} (avg #{ActiveSupport::NumberHelper.number_to_human_size(output_bytes / commands.count)} each)"
    puts "  command text: #{ActiveSupport::NumberHelper.number_to_human_size(command_bytes)}"
    puts "  output uncompressed: #{ActiveSupport::NumberHelper.number_to_human_size(uncompressed)} (#{(uncompressed.to_f / [ output_bytes, 1 ].max).round(1)}x compression)"

    puts
    puts "Per-turn volume:"
    printf "%-6s %-9s %s\n", "Turn", "Commands", "Stored"
    puts "-" * 40
    Command.where(game: game).group(:turn).count.sort.each do |turn, count|
      bytes = Command.where(game: game, turn: turn).sum { |c| c.output.bytesize }
      printf "%-6s %-9d %s\n", turn || "nil", count, ActiveSupport::NumberHelper.number_to_human_size(bytes)
    end

    puts
    puts "Largest 10 outputs (what dominates the journal):"
    Command.where(game: game)
      .order(Arel.sql("LENGTH(output) DESC"))
      .limit(10)
      .each do |c|
      printf "  %5d  %-12s  turn %-5s  %-10s  %s\n",
             c.sequence, c.country&.name || "?", c.turn || "-",
             ActiveSupport::NumberHelper.number_to_human_size(c.output.bytesize), c.command.to_s[0, 40]
    end
  end

  desc "Report world snapshot sizes and growth (GAME_ID=1 or GAME_NAME=alpha)"
  task snapshots: :environment do
    game = find_game
    snapshots = WorldSnapshot.where(game: game).order(:turn)

    if snapshots.empty?
      puts "No snapshots for game #{game.name}."
      next
    end

    fulls = snapshots.select(&:full?)
    deltas = snapshots.select(&:delta?)

    total_bytes = snapshots.sum { |s| s.data.bytesize }
    full_bytes = fulls.sum { |s| s.data.bytesize }
    delta_bytes = deltas.sum { |s| s.data.bytesize }

    puts "Game: #{game.name} (#{game.world_x}x#{game.world_y}, #{game.blitz? ? 'blitz' : 'long-term'})"
    puts "Snapshots: #{snapshots.count} (#{fulls.count} full, #{deltas.count} delta)"
    puts "Turns: #{snapshots.first.turn}–#{snapshots.last.turn}"
    puts
    puts "Total stored: #{ActiveSupport::NumberHelper.number_to_human_size(total_bytes)}"
    puts "  Full snapshots: #{ActiveSupport::NumberHelper.number_to_human_size(full_bytes)} (avg #{ActiveSupport::NumberHelper.number_to_human_size(fulls.any? ? full_bytes / fulls.count : 0)} each)"
    puts "  Delta snapshots: #{ActiveSupport::NumberHelper.number_to_human_size(delta_bytes)} (avg #{ActiveSupport::NumberHelper.number_to_human_size(deltas.any? ? delta_bytes / deltas.count : 0)} each)"
    puts
    puts "Per-snapshot detail:"
    printf "%-6s %-6s %-10s %s\n", "Turn", "Kind", "Size", "Captured"
    puts "-" * 50
    snapshots.each do |s|
      printf "%-6d %-6s %-10s %s\n",
             s.turn, s.kind, ActiveSupport::NumberHelper.number_to_human_size(s.data.bytesize),
             s.captured_at.strftime("%Y-%m-%d %H:%M")
    end

    # Reconstruct the latest turn and report its uncompressed size, to show
    # what a full in-memory state costs.
    latest = snapshots.last
    state = WorldSnapshot.reconstruct(game: game, turn: latest.turn)
    if state
      json_size = JSON.generate(state).bytesize
      puts
      puts "Reconstructed state at turn #{latest.turn}: #{ActiveSupport::NumberHelper.number_to_human_size(json_size)} uncompressed JSON"
    end
  end

  def find_game
    if ENV["GAME_ID"]
      Game.find(ENV["GAME_ID"])
    elsif ENV["GAME_NAME"]
      Game.find_by!(name: ENV["GAME_NAME"])
    else
      abort "Specify a game with GAME_ID=1 or GAME_NAME=alpha"
    end
  end

  def time_ago(timestamp)
    mins = ((Time.current - timestamp) / 60).round
    return "#{mins}m" if mins < 60
    "#{mins / 60}h"
  end
end
