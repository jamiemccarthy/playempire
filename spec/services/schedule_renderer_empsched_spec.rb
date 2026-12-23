require "rails_helper"
require Rails.root.join("game_containers/lib/game_containers").to_s
require "open3"

# Runs Empire's own schedule parser (`empsched`, from the server image the app
# deploys) over rendered schedules, so a format Empire can't read fails here
# rather than in a running game. In CI a missing Docker or image fails the
# spec; on a laptop without them it is skipped. The image is amd64 only, so on
# an Apple silicon Mac the automatic pull fails and the spec skips until it is
# pulled by hand with `docker pull --platform linux/amd64 <image>`.
RSpec.describe ScheduleRenderer, type: :service do
  def empserver_image = GameContainers::Docker::PRODUCTION_IMAGE

  def image_available?
    return false unless system("docker", "info", out: File::NULL, err: File::NULL)

    system("docker", "image", "inspect", empserver_image, out: File::NULL, err: File::NULL) ||
      system("docker", "pull", "--quiet", empserver_image, out: File::NULL, err: File::NULL)
  end

  before do
    next if image_available?
    raise "Docker or #{empserver_image} is unavailable" if ENV["CI"]

    skip "needs Docker and #{empserver_image}"
  end

  # Returns [exit status, the update times empsched lists].
  def empsched(schedule, count:)
    Dir.mktmpdir do |dir|
      # The image runs as its own uid, not this process's, so the directory
      # Dir.mktmpdir makes readable only by its owner has to be opened up.
      File.chmod(0o755, dir)
      File.write(File.join(dir, "schedule"), "#{schedule}\n")
      File.chmod(0o644, File.join(dir, "schedule"))
      out, err, status = Open3.capture3(
        "docker", "run", "--rm", "--env", "TZ=UTC",
        "--volume", "#{dir}:/sched:ro", "--entrypoint", "empsched", empserver_image,
        "-n", count.to_s, "/sched/schedule"
      )
      times = out.lines.map { |line| Time.strptime("#{line.strip} UTC", "%a %b %e %H:%M:%S %Y %Z") }
      [ status.exitstatus, times, err ]
    end
  end

  def render(**options)
    ScheduleRenderer.new(GameOptions.new(name: "alpha", **options)).render
  end

  # R-20
  describe "a game open around the clock" do
    it "has a parser that rejects a schedule it can't read" do
      status, times, err = empsched("every ten minutes", count: 3)

      expect(status).not_to eq(0)
      expect(times).to be_empty
      expect(err).to include("unintelligible")
    end

    it "accepts the blitz shape as updates every update_minutes" do
      status, times, = empsched(render(update_minutes: 15), count: 3)

      expect(status).to eq(0)
      expect(times.size).to eq(3)
      expect(times.each_cons(2).map { |a, b| b - a }).to all(eq(15.minutes))
    end

    it "accepts the daily shape, starting at starts_at" do
      starts_at = Time.utc(2030, 1, 5, 20, 0)
      status, times, = empsched(render(starts_at: starts_at), count: 3)

      expect(status).to eq(0)
      expect(times).to eq([ starts_at, starts_at + 2.hours, starts_at + 4.hours ])
    end

    # A restarted server reads the schedule again with a later clock. Counting
    # from a fixed point in the file keeps the update times where they were.
    it "keeps a start-now game's update times on the anchor's cadence, whenever the file is read" do
      anchor = 37.minutes.ago.utc.change(sec: 0)
      schedule = ScheduleRenderer.new(GameOptions.new(name: "alpha", update_minutes: 10), anchor: anchor).render
      status, times, = empsched(schedule, count: 6)

      expect(status).to eq(0)
      expect(times.first).to eq(anchor)
      expect(times.each_cons(2).map { |a, b| b - a }).to all(eq(10.minutes))
    end

    it "accepts the scheduled-end shape, with no update after ends_at" do
      ends_at = 1.hour.from_now.utc.change(sec: 0)
      status, times, = empsched(render(ends_at: ends_at, update_minutes: 10), count: 20)

      expect(status).to eq(0)
      expect(times).not_to be_empty
      expect(times).to all(be <= ends_at)
    end

    it "accepts both together, stopping the repeating updates at ends_at" do
      starts_at = Time.utc(2030, 1, 5, 20, 0)
      ends_at = Time.utc(2030, 1, 5, 20, 25)
      status, times, = empsched(render(starts_at: starts_at, ends_at: ends_at, update_minutes: 10), count: 20)

      expect(status).to eq(0)
      expect(times).to eq([ starts_at, starts_at + 10.minutes, starts_at + 20.minutes ])
    end
  end

  # R-166
  describe "a game with hours of play" do
    it "has updates at the same times every day" do
      starts_at = Time.utc(2030, 1, 5, 23, 30)
      status, times, = empsched(render(starts_at: starts_at, opens_utc_hour: 22, closes_utc_hour: 2, update_minutes: 90,
                                       ends_at: Time.utc(2030, 1, 7, 0, 30)), count: 20)

      expect(status).to eq(0)
      expect(times).to eq([ Time.utc(2030, 1, 6, 0, 30), Time.utc(2030, 1, 6, 2), Time.utc(2030, 1, 6, 23),
                            Time.utc(2030, 1, 7, 0, 30) ])
    end

    it "has no updates when the game ends before its first one" do
      starts_at = Time.utc(2030, 1, 5, 22)
      status, times, = empsched(render(starts_at: starts_at, opens_utc_hour: 22, closes_utc_hour: 2,
                                       ends_at: starts_at + 5.minutes), count: 3)

      expect(status).to eq(0)
      expect(times).to be_empty
    end
  end
end
