require "json"
require_relative "../../game_containers/lib/game_containers"

RSpec.describe GameContainers::Docker do
  let(:manager) { described_class.new(image: "empserver:test", tools_image: "empserver:tools-test") }

  # Runs the example with EMPIRE_CONTAINER_NETWORK set to `value` (nil unsets
  # it), then restores whatever it was.
  def with_container_network(value)
    original = ENV["EMPIRE_CONTAINER_NETWORK"]
    value.nil? ? ENV.delete("EMPIRE_CONTAINER_NETWORK") : ENV["EMPIRE_CONTAINER_NETWORK"] = value
    yield
  ensure
    original.nil? ? ENV.delete("EMPIRE_CONTAINER_NETWORK") : ENV["EMPIRE_CONTAINER_NETWORK"] = original
  end

  # R-74
  describe "#create on a network or a published port" do
    it "publishes the port on 127.0.0.1 when no container network is configured" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "create", "--name", "playempire-game-7",
              "--label", "empire.game_id=7", "--restart", "unless-stopped",
              "--memory", "64m", "--cpus", "1.0",
              "-v", "playempire-game-7-config:/usr/local/etc/empire:ro",
              "-v", "playempire-game-7-data:/usr/local/var/empire",
              "-v", "playempire-game-7-backup:/backup",
              *described_class::SECURITY_OPTIONS,
              "-e", "EMPIRE_WORLD_X=64",
              "-p", "127.0.0.1:20007:6665",
              "empserver:test")
        .and_return([ "  abc123\n", double(success?: true) ])

      id = with_container_network(nil) do
        manager.create(game_id: 7, env: { "EMPIRE_WORLD_X" => "64" })
      end

      expect(id).to eq("abc123")
    end

    it "joins the configured network, and publishes no port, when one is set" do
      expect(Open3).to receive(:capture2e) do |_docker, *args|
        expect(args).to include("--network", "kamal")
        expect(args).not_to include("-p")
        [ "abc123\n", double(success?: true) ]
      end

      with_container_network("kamal") { manager.create(game_id: 7, env: {}) }
    end

    it "mounts only named volumes, never a path on the host" do
      expect(Open3).to receive(:capture2e) do |_docker, *args|
        mounts = args.each_cons(2).select { |flag, _| flag == "-v" }.map(&:last)
        expect(mounts.length).to eq(3)
        expect(mounts).to all(satisfy { |mount| !mount.start_with?("/") })
        [ "abc123\n", double(success?: true) ]
      end

      manager.create(game_id: 7, env: {})
    end
  end

  # R-22
  describe "#create" do
    it "raises on failure" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: conflict\n", double(success?: false) ])

      expect {
        manager.create(game_id: 1, env: {})
      }.to raise_error(GameContainers::Docker::Error)
    end
  end

  # R-74
  describe ".endpoint_for" do
    it "is the container's name and Empire's port when a container network is configured" do
      with_container_network("kamal") do
        expect(GameContainers.endpoint_for(7)).to eq([ "playempire-game-7", 6665 ])
      end
    end

    it "is localhost and the game's published port when none is" do
      with_container_network(nil) do
        expect(GameContainers.endpoint_for(7)).to eq([ "127.0.0.1", 20_007 ])
      end
    end
  end

  # R-74
  describe "#write_config" do
    def docker_ok(output) = [ output, double(success?: true) ]

    before do
      allow(SecureRandom).to receive(:hex).with(4).and_return("beef")
      allow(Open3).to receive(:capture2e).and_return(docker_ok(""))
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("0\n"))
      allow(Open3).to receive(:capture3).and_return([ "", "", double(success?: true) ])
    end

    it "runs a short-lived container with the config volume, no network, and the content as base64" do
      manager.write_config("playempire-game-7", { "econfig" => "WORLD_X 64\n", "schedule" => "every 10 minutes\n" },
                           executable: %w[schedule])

      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-7-task-beef", "--network", "none",
        "--memory", "64m", *described_class::SECURITY_OPTIONS, "-v", "playempire-game-7-config:/volume",
        "-e", "CONFIG_FILE_0=#{[ "WORLD_X 64\n" ].pack("m0")}",
        "-e", "CONFIG_FILE_1=#{[ "every 10 minutes\n" ].pack("m0")}",
        "empserver:tools-test", "sh", "-c", a_string_including("chmod 0755 /volume/.schedule.new")
                                       .and(a_string_including("chmod 0644 /volume/.econfig.new"))
      )
      expect(Open3).to have_received(:capture2e).with("docker", "start", "playempire-game-7-task-beef")
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "-f", "playempire-game-7-task-beef")
    end

    it "passes content that decodes back to exactly what was given" do
      content = "WORLD_X 64\nquote ' \" $HOME \\ \u00e9\n"
      env_value = nil
      allow(Open3).to receive(:capture2e).with("docker", "create", any_args) do |*args|
        env_value = args.find { |arg| arg.start_with?("CONFIG_FILE_0=") }
        docker_ok("id\n")
      end

      manager.write_config("playempire-game-7", { "econfig" => content })

      expect(env_value.delete_prefix("CONFIG_FILE_0=").unpack1("m").force_encoding("UTF-8")).to eq(content)
    end

    it "removes the task container even when the script exits non-zero" do
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("1\n"))
      allow(Open3).to receive(:capture3).and_return([ "", "mv: disk full", double(success?: true) ])

      expect { manager.write_config("playempire-game-7", { "econfig" => "x" }) }
        .to raise_error(GameContainers::Docker::Error, /mv: disk full/)
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "-f", "playempire-game-7-task-beef")
    end

    it "refuses a container name that isn't an app-created game's, without calling Docker" do
      expect { manager.write_config("playempire-game-7-data", { "econfig" => "x" }) }
        .to raise_error(GameContainers::Docker::Error, /not an app-created game container/)
      expect(Open3).not_to have_received(:capture2e)
    end

    it "refuses a file name that isn't lowercase letters and underscores, without calling Docker" do
      [ "../econfig", "econfig; rm", "Econfig", "a.b", "" ].each do |file|
        expect { manager.write_config("playempire-game-7", { file => "x" }) }
          .to raise_error(GameContainers::Docker::Error, /Refusing to write config file/), "accepted #{file.inspect}"
      end
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-74
  describe "#read_config" do
    def docker_ok(output) = [ output, double(success?: true) ]

    before do
      allow(SecureRandom).to receive(:hex).with(4).and_return("beef")
      allow(Open3).to receive(:capture2e).and_return(docker_ok(""))
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("0\n"))
    end

    it "returns the file's contents" do
      allow(Open3).to receive(:capture3).and_return([ "Fevery 10 minutes\n", "", double(success?: true) ])

      expect(manager.read_config("playempire-game-7", "schedule")).to eq("every 10 minutes\n")
      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-7-task-beef", "--network", "none",
        "--memory", "64m", *described_class::SECURITY_OPTIONS, "-v", "playempire-game-7-config:/volume:ro",
        "empserver:tools-test", "sh", "-c", a_string_including("/volume/schedule")
      )
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "-f", "playempire-game-7-task-beef")
    end

    it "returns an empty string, not nil, for a file that exists but is empty" do
      allow(Open3).to receive(:capture3).and_return([ "F", "", double(success?: true) ])

      expect(manager.read_config("playempire-game-7", "schedule")).to eq("")
    end

    it "is nil when the volume doesn't have the file" do
      allow(Open3).to receive(:capture3).and_return([ "", "", double(success?: true) ])

      expect(manager.read_config("playempire-game-7", "schedule")).to be_nil
    end

    it "refuses a bad container name or file name, without calling Docker" do
      expect { manager.read_config("other-game-7", "schedule") }
        .to raise_error(GameContainers::Docker::Error, /not an app-created game container/)
      expect { manager.read_config("playempire-game-7", "../secrets") }
        .to raise_error(GameContainers::Docker::Error, /Refusing to read config file/)
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-76
  describe "#read_newcap_script" do
    def docker_ok(output) = [ output, double(success?: true) ]

    before do
      allow(SecureRandom).to receive(:hex).with(4).and_return("beef")
      allow(Open3).to receive(:capture2e).and_return(docker_ok(""))
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("0\n"))
    end

    it "reads the script from the game's data volume, mounted read-only" do
      allow(Open3).to receive(:capture3).and_return([ "Fadd 1 1 1 p\nnewcap 1 4,2\n", "", double(success?: true) ])

      expect(manager.read_newcap_script("playempire-game-7")).to eq("add 1 1 1 p\nnewcap 1 4,2\n")
      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-7-task-beef", "--network", "none",
        "--memory", "64m", *described_class::SECURITY_OPTIONS, "-v", "playempire-game-7-data:/volume:ro",
        "empserver:tools-test", "sh", "-c", a_string_including("/volume/newcap_script")
      )
    end

    it "is nil before create_world has written it" do
      allow(Open3).to receive(:capture3).and_return([ "", "", double(success?: true) ])

      expect(manager.read_newcap_script("playempire-game-7")).to be_nil
    end

    it "refuses a name that isn't an app-created game container's, without calling Docker" do
      expect { manager.read_newcap_script("playempire-empire-alpha") }
        .to raise_error(GameContainers::Docker::Error, /not an app-created game container/)
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-21
  describe "#create_world" do
    def docker_ok(output) = [ output, double(success?: true) ]

    before do
      allow(SecureRandom).to receive(:hex).with(4).and_return("beef")
      allow(Open3).to receive(:capture2e).and_return(docker_ok(""))
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("0\n"))
      allow(Open3).to receive(:capture3).and_return([ "", "", double(success?: true) ])
    end

    it "runs files -f and then fairland straight from the game image, with no shell" do
      manager.create_world("playempire-game-7", %w[3 30 6 2 10 20])

      volumes = [ "-v", "playempire-game-7-config:/usr/local/etc/empire:ro", "-v", "playempire-game-7-data:/usr/local/var/empire" ]
      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-7-task-beef", "--network", "none", "--memory", "64m",
        *described_class::SECURITY_OPTIONS, *volumes, "empserver:test", "/usr/local/sbin/files", "-f"
      ).ordered
      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-7-task-beef", "--network", "none", "--memory", "64m",
        *described_class::SECURITY_OPTIONS, *volumes, "empserver:test",
        "/usr/local/sbin/fairland", "-q", "-s", "/usr/local/var/empire/newcap_script", "3", "30", "6", "2", "10", "20"
      ).ordered
    end

    it "refuses a bad container name or fairland arguments, without calling Docker" do
      expect { manager.create_world("other-game-7", %w[3 30 6 2 10 20]) }
        .to raise_error(GameContainers::Docker::Error, /not an app-created game container/)
      expect { manager.create_world("playempire-game-7", [ "3", "30", "6", "2", "10", "2; rm -rf /" ]) }
        .to raise_error(GameContainers::Docker::Error, /Refusing fairland arguments/)
      expect { manager.create_world("playempire-game-7", %w[3 30 6 2]) }
        .to raise_error(GameContainers::Docker::Error, /Refusing fairland arguments/)
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-87
  describe "the restrictions on every container it runs" do
    def docker_ok(output) = [ output, double(success?: true) ]

    # The arguments of each `docker create` the block makes.
    def creates_made
      creates = []
      allow(Open3).to receive(:capture2e) do |_docker, *args|
        creates << args if args.first == "create"
        args.first == "wait" ? docker_ok("0\n") : docker_ok("tmp1\n")
      end
      allow(Open3).to receive(:capture3).and_return([ "", "", double(success?: true) ])
      yield
      creates
    end

    def restricted?(args) = args.each_cons(described_class::SECURITY_OPTIONS.size).include?(described_class::SECURITY_OPTIONS)

    it "takes away capabilities, privilege gain, filesystem writes outside volumes, unbounded processes and core dumps" do
      expect(described_class::SECURITY_OPTIONS).to eq(
        %w[--cap-drop ALL --security-opt no-new-privileges --read-only --pids-limit 64 --ulimit core=0]
      )
    end

    it "applies to a game container" do
      creates = creates_made { manager.create(game_id: 7, env: {}) }

      expect(creates.size).to eq(1)
      expect(creates).to all(satisfy { |args| restricted?(args) })
    end

    it "applies to the short-lived containers that write and read volume files and build the world" do
      creates = creates_made do
        manager.write_config("playempire-game-7", { "schedule" => "every 10 minutes\n" })
        manager.read_config("playempire-game-7", "schedule")
        manager.read_newcap_script("playempire-game-7")
        manager.create_world("playempire-game-7", %w[3 30 6 2 10 20])
      end

      expect(creates.size).to eq(5)
      expect(creates).to all(satisfy { |args| restricted?(args) })
    end

    it "applies to the container that reads the newest archive, which also has no network" do
      creates = creates_made { manager.read_newest_archive(container_name: "playempire-game-7") }

      expect(creates.size).to eq(1)
      expect(creates).to all(satisfy { |args| restricted?(args) && args.each_cons(2).include?([ "--network", "none" ]) })
    end
  end

  # R-22
  describe "#start" do
    it "runs docker start" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "start", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.start(container_id: "abc123")
    end
  end

  # R-22
  describe "#stop" do
    it "runs docker stop" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "stop", "-t", "30", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.stop(container_id: "abc123")
    end

    it "raises NotFound for a missing container" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: No such container: abc\n", double(success?: false) ])

      expect { manager.stop(container_id: "abc") }.to raise_error(GameContainers::Docker::NotFound)
    end
  end

  # R-22
  describe "#destroy" do
    it "runs docker rm -f -v" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "rm", "-f", "-v", "abc123")
        .and_return([ "abc123\n", double(success?: true) ])

      manager.destroy(container_id: "abc123")
    end
  end

  # R-22
  describe "#available?" do
    def spawning(*command)
      allow(Process).to receive(:spawn).with("docker", "info", out: File::NULL, err: File::NULL)
        .and_wrap_original { |original, *, **options| original.call(*command, **options) }
    end

    it "is true when docker info succeeds" do
      spawning("true")
      expect(manager.available?).to be true
    end

    it "is false when docker info fails" do
      spawning("false")
      expect(manager.available?).to be false
    end

    it "gives up on a docker info that doesn't answer in time" do
      stub_const("GameContainers::Docker::AVAILABILITY_TIMEOUT", 0.2)
      spawning("sleep", "5")

      started = Time.now
      expect(manager.available?).to be false
      expect(Time.now - started).to be < 2
    end
  end

  # R-22
  describe "#remove_volumes" do
    it "removes the container's named data, backup and config volumes" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "volume", "rm", "--force", "playempire-game-3-data", "playempire-game-3-backup",
              "playempire-game-3-config")
        .and_return([ "", double(success?: true) ])

      manager.remove_volumes("playempire-game-3")
    end

    it "raises with Docker's message when it refuses" do
      allow(Open3).to receive(:capture2e).and_return([ "volume is in use", double(success?: false) ])

      expect { manager.remove_volumes("playempire-game-3") }.to raise_error(GameContainers::Docker::Error, /volume is in use/)
    end

    it "refuses any name that isn't an app-created game container's, without calling Docker" do
      allow(Open3).to receive(:capture2e)

      [ "playempire-empire-alpha", "playempire-game-", "playempire-game-3-data", "other-game-3", "", nil ].each do |name|
        expect { manager.remove_volumes(name) }
          .to raise_error(GameContainers::Docker::Error, /not an app-created game container/), "accepted #{name.inspect}"
      end
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-22
  describe "#read_newest_archive" do
    def docker_ok(output) = [ output, double(success?: true) ]
    def docker_failed(output) = [ output, double(success?: false) ]

    before do
      allow(Open3).to receive(:capture2e).with("docker", "create", any_args).and_return(docker_ok("tmp1\n"))
      allow(Open3).to receive(:capture2e).with("docker", "rm", "tmp1").and_return(docker_ok("tmp1\n"))
    end

    it "returns the newest archive's name and contents" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "20260913T142300Z.tar.gz\ngzip-bytes", "", double(success?: true) ])

      expect(manager.read_newest_archive(container_name: "playempire-game-3"))
        .to eq(name: "20260913T142300Z.tar.gz", data: "gzip-bytes")
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "tmp1")
    end

    it "is nil when the volume holds no archives" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "", "", double(success?: true) ])

      expect(manager.read_newest_archive(container_name: "playempire-game-3")).to be_nil
    end

    it "raises with Docker's message when the reader can't be created" do
      allow(Open3).to receive(:capture2e).with("docker", "create", any_args)
        .and_return(docker_failed("Error response from daemon: denied"))

      expect { manager.read_newest_archive(container_name: "playempire-game-3") }
        .to raise_error(GameContainers::Docker::Error, /playempire-game-3: Error response from daemon: denied/)
    end

    it "raises with Docker's error output but never the archive's bytes when reading fails" do
      allow(Open3).to receive(:capture3).with("docker", "start", "--attach", "tmp1", binmode: true)
        .and_return([ "an archive name with spaces.tar.gz\nsecret-bytes", "cat: read error", double(success?: false) ])

      expect { manager.read_newest_archive(container_name: "playempire-game-3") }
        .to raise_error(GameContainers::Docker::Error) { |error|
          expect(error.message).to include("cat: read error")
          expect(error.message).not_to include("secret-bytes")
        }
      expect(Open3).to have_received(:capture2e).with("docker", "rm", "tmp1")
    end
  end

  # R-22
  describe "#list" do
    it "returns containers with id, name, the game label, status, image, and what Docker's restart policy has done" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "ps", "-a",
              "--filter", "label=empire.game_id",
              "--format", "{{.ID}}\t{{.Names}}\t{{.Label \"empire.game_id\"}}\t{{.Status}}")
        .and_return([ "abc\tplayempire-game-1\t1\tUp 2 minutes\n" \
                      "def\tplayempire-game-2\t2\tRestarting (1) 5 seconds ago\n",
                      double(success?: true) ])
      expect(Open3).to receive(:capture2e)
        .with("docker", "inspect", "--format",
              "{{.Name}}\t{{.Config.Image}}\t{{.RestartCount}}\t{{.State.Restarting}}\t{{.State.StartedAt}}",
              "playempire-game-1", "playempire-game-2")
        .and_return([ "/playempire-game-1\tempserver:old\t0\tfalse\t2026-10-22T09:00:00.1Z\n" \
                      "/playempire-game-2\tempserver:new\t7\ttrue\t2026-10-22T09:58:00.2Z\n",
                      double(success?: true) ])

      result = manager.list

      expect(result.length).to eq(2)
      expect(result[0]).to eq(
        id: "abc", name: "playempire-game-1",
        labels: { "empire.game_id" => "1" }, status: "running",
        image: "empserver:old", restart_count: 0, restarting: false, started_at: "2026-10-22T09:00:00.1Z"
      )
      expect(result[1]).to eq(
        id: "def", name: "playempire-game-2",
        labels: { "empire.game_id" => "2" }, status: "restarting",
        image: "empserver:new", restart_count: 7, restarting: true, started_at: "2026-10-22T09:58:00.2Z"
      )
    end

    it "still lists the containers when Docker won't give their image and restart facts" do
      allow(Open3).to receive(:capture2e).with("docker", "ps", any_args)
        .and_return([ "abc\tplayempire-game-1\t1\tUp 2 minutes\n", double(success?: true) ])
      allow(Open3).to receive(:capture2e).with("docker", "inspect", any_args)
        .and_return([ "", double(success?: false) ])

      expect(manager.list).to eq([
        { id: "abc", name: "playempire-game-1", labels: { "empire.game_id" => "1" }, status: "running" }
      ])
    end

    it "sets empty labels for a container that predates the label" do
      expect(Open3).to receive(:capture2e).with("docker", "ps", any_args)
        .and_return([ "abc\tplayempire-game-9\t\tUp 2 minutes\n",
                      double(success?: true) ])
      allow(Open3).to receive(:capture2e).with("docker", "inspect", any_args)
        .and_return([ "", double(success?: false) ])

      result = manager.list

      expect(result[0]).to eq(
        id: "abc", name: "playempire-game-9", labels: {}, status: "running"
      )
    end

    it "returns empty array on failure" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "", double(success?: false) ])

      expect(manager.list).to eq([])
    end
  end

  # R-22
  describe "#status_for" do
    it "returns Docker's status for a named container" do
      expect(Open3).to receive(:capture2e)
        .with("docker", "inspect", "--format", "{{.State.Status}}", "playempire-game-3")
        .and_return([ "running\n", double(success?: true) ])

      expect(manager.status_for("playempire-game-3")).to eq("running")
    end

    it "returns nil for a container Docker does not have" do
      expect(Open3).to receive(:capture2e)
        .and_return([ "Error: No such object\n", double(success?: false) ])

      expect(manager.status_for("playempire-game-999")).to be_nil
    end
  end

  # R-22
  describe "#list_archives" do
    def docker_ok(output) = [ output, double(success?: true) ]

    before do
      allow(SecureRandom).to receive(:hex).with(4).and_return("beef")
      allow(Open3).to receive(:capture2e).and_return(docker_ok(""))
      allow(Open3).to receive(:capture2e).with("docker", "wait", anything).and_return(docker_ok("0\n"))
    end

    it "lists the archive names in the backup volume, newest first, through a read-only helper" do
      allow(Open3).to receive(:capture3)
        .and_return([ "20260913T132300Z.tar.gz\n20260913T142300Z.tar.gz\n.20260913T152300Z.tar.gz.tmp\n", "", double(success?: true) ])

      expect(manager.list_archives(container_name: "playempire-game-3"))
        .to eq(%w[20260913T142300Z.tar.gz 20260913T132300Z.tar.gz])
      expect(Open3).to have_received(:capture2e).with(
        "docker", "create", "--name", "playempire-game-3-task-beef", "--network", "none", "--memory", "64m",
        *described_class::SECURITY_OPTIONS, "-v", "playempire-game-3-backup:/volume:ro",
        "empserver:tools-test", "sh", "-c", "ls /volume"
      )
    end

    it "refuses a name that isn't an app-created game container's, without calling Docker" do
      expect { manager.list_archives(container_name: "empire-alpha") }
        .to raise_error(GameContainers::Docker::Error, /not an app-created game container/)
      expect(Open3).not_to have_received(:capture2e)
    end
  end

  # R-22
  describe "container naming" do
    it "uses the game id" do
      expect(GameContainers.container_name(42)).to eq("playempire-game-42")
    end

    it "reads the game id back only from a name it gave" do
      expect(GameContainers.game_id_from("playempire-game-42")).to eq(42)
      [ "playempire-game-", "playempire-game-4x", "other-game-4", "playempire-game-4/../x", nil ].each do |name|
        expect(GameContainers.game_id_from(name)).to be_nil, "accepted #{name.inspect}"
      end
    end
  end

  # R-22
  describe "default image" do
    def with_rails_env(value)
      original = ENV["RAILS_ENV"]
      value.nil? ? ENV.delete("RAILS_ENV") : ENV["RAILS_ENV"] = value
      yield
    ensure
      original.nil? ? ENV.delete("RAILS_ENV") : ENV["RAILS_ENV"] = original
    end

    it "uses the dev image outside production" do
      expect(Open3).to receive(:capture2e)
        .with("docker", *any_args) do |_, *args|
          expect(args).to include("empserver:4.4.1")
          [ "  id\n", double(success?: true) ]
        end
      with_rails_env("development") { described_class.new.create(game_id: 1, env: {}) }
    end

    it "uses the production image in production" do
      expect(Open3).to receive(:capture2e) do |_, *args|
        expect(args).to include(described_class::PRODUCTION_IMAGE)
        [ "  id\n", double(success?: true) ]
      end
      with_rails_env("production") { described_class.new.create(game_id: 1, env: {}) }
    end
  end
end
