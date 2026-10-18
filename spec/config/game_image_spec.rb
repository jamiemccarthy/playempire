require "rails_helper"
require "open3"

# R-86
RSpec.describe "Getting the game image onto the production host" do
  let(:hook) { Rails.root.join(".kamal/hooks/pre-app-boot").read }

  it "pulls the image ContainerManager runs in production, before anything boots" do
    expect(hook).to include("IMAGE=#{ContainerManager::PRODUCTION_IMAGE}\n")
    expect(hook).to include('docker pull --quiet "$IMAGE"')
  end
end

# Inspects the pinned image itself, so the image ContainerManager runs in
# production is one built to run unprivileged. In CI a missing Docker or image
# fails the spec; on a laptop without them it is skipped.
# R-87
RSpec.describe "The game image's user" do
  let(:image) { ContainerManager::PRODUCTION_IMAGE }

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
