require "rails_helper"
require Rails.root.join("game_containers/lib/game_containers").to_s
require "open3"

# R-86
RSpec.describe "Getting the game image onto the production host" do
  let(:hook) { Rails.root.join(".kamal/hooks/pre-app-boot").read }

  it "pulls the game and tools images ContainerManager runs in production, before anything boots" do
    images = hook[/^IMAGES="([^"]*)"$/, 1].to_s.split

    expect(images).to contain_exactly(GameContainers::Docker::PRODUCTION_IMAGE, GameContainers::Docker::PRODUCTION_TOOLS_IMAGE)
    expect(hook).to include('docker pull --quiet "$IMAGE"')
  end
end

# Inspects the pinned image itself, so the image ContainerManager runs in
# production is one built to run unprivileged. In CI a missing Docker or image
# fails the spec; on a laptop without them it is skipped.
# R-87
RSpec.describe "The game image's user" do
  let(:image) { GameContainers::Docker::PRODUCTION_IMAGE }

  def image_available?
    return false unless system("docker", "info", out: File::NULL, err: File::NULL)

    system("docker", "image", "inspect", image, out: File::NULL, err: File::NULL) ||
      system("docker", "pull", "--quiet", image, out: File::NULL, err: File::NULL)
  end

  before do
    next if image_available?
    raise "Docker or #{image} is unavailable" if ENV["CI"]

    skip "needs Docker and #{image}"
  end

  it "is not root" do
    user, status = Open3.capture2("docker", "image", "inspect", "--format", "{{.Config.User}}", image)

    expect(status).to be_success
    expect(user.strip).to eq("empire")
  end
end

# Lists what the pinned image holds, so a shell or general-purpose tools can't
# come back into it unnoticed: code that took over the server should find
# nothing to run. Docker and the image as above.
# R-88
RSpec.describe "What the game image holds" do
  let(:image) { GameContainers::Docker::PRODUCTION_IMAGE }

  def image_available?
    return false unless system("docker", "info", out: File::NULL, err: File::NULL)

    system("docker", "image", "inspect", image, out: File::NULL, err: File::NULL) ||
      system("docker", "pull", "--quiet", image, out: File::NULL, err: File::NULL)
  end

  before do
    next if image_available?
    raise "Docker or #{image} is unavailable" if ENV["CI"]

    skip "needs Docker and #{image}"
  end

  # Every path in the image's filesystem, from `docker export` of a container
  # that is created but never started.
  def image_paths
    id, status = Open3.capture2("docker", "create", image)
    raise "docker create failed" unless status.success?

    listing, status = Open3.pipeline_r([ "docker", "export", id.strip ], [ "tar", "-t" ]) do |out, threads|
      [ out.read, threads.last.value ]
    end
    raise "docker export failed" unless status.success?

    listing.lines.map { |line| "/" + line.chomp.delete_suffix("/") }
  ensure
    system("docker", "rm", id.strip, out: File::NULL, err: File::NULL) if id
  end

  it "has Empire's programs and its backup program, and no other program" do
    programs = image_paths.select { |path| path.match?(%r{\A/(usr/(local/)?)?s?bin/[^/]+\z}) }

    expect(programs).to contain_exactly(
      "/bin/sh",
      *%w[emp_server files fairland empsched pconfig empire-backup].map { |name| "/usr/local/sbin/#{name}" }
    )
  end

  it "answers anything but the backup command with a refusal from its /bin/sh" do
    out, err, status = Open3.capture3("docker", "run", "--rm", "--entrypoint", "/bin/sh", image, "-c", "echo hi")

    expect(status.exitstatus).to eq(127)
    expect(out).to be_empty
    expect(err).to include("no shell")
  end
end
