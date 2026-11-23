# Copy to spec/middleware/cloudflare_real_ip_spec.rb alongside the middleware.
require "rails_helper"

RSpec.describe CloudflareRealIp do
  # Returns the env the middleware handed downstream, so each example can
  # inspect what it rewrote.
  def call_with(env)
    seen = nil
    app = ->(passed) { seen = passed; [ 200, {}, [ "ok" ] ] }
    described_class.new(app).call(env)
    seen
  end

  # 162.158.0.0/15 is a published Cloudflare range. 198.51.100.0/24 and
  # 203.0.113.0/24 are documentation ranges, which Cloudflare doesn't use.
  let(:cloudflare_edge) { "162.158.1.1" }
  let(:not_cloudflare) { "198.51.100.4" }

  describe "when the connection arrived through Cloudflare" do
    it "adopts the address from CF-Connecting-IP" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => cloudflare_edge,
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("203.0.113.9")
      expect(env["HTTP_X_FORWARDED_FOR"]).to eq("203.0.113.9")
    end

    # Production's chain: kamal-proxy appends the Cloudflare edge it accepted
    # the connection from, then Thruster, in front of Puma, appends
    # kamal-proxy's own container address.
    it "looks past our own proxy's private address at the end of the chain" do
      env = call_with(
        "REMOTE_ADDR" => "127.0.0.1",
        "HTTP_X_FORWARDED_FOR" => "#{cloudflare_edge}, 172.18.0.5",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("203.0.113.9")
      expect(env["HTTP_X_FORWARDED_FOR"]).to eq("203.0.113.9")
    end

    it "ignores client-supplied entries earlier in the forwarded chain" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => "10.0.0.1, #{cloudflare_edge}",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("203.0.113.9")
    end

    it "handles an IPv6 edge address" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => "2606:4700::1",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("203.0.113.9")
    end
  end

  describe "when the connection did not arrive through Cloudflare" do
    it "refuses a spoofed header sent straight to the origin" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => not_cloudflare,
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
      expect(env["HTTP_X_FORWARDED_FOR"]).to eq(not_cloudflare)
    end

    it "refuses a forwarded chain forged to end in a Cloudflare range" do
      # The client controls what it sends; kamal-proxy still appends the
      # address it saw, so the real peer stays last.
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => "#{cloudflare_edge}, #{not_cloudflare}",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end

    it "refuses a direct connection even behind our own proxy's private hop" do
      env = call_with(
        "REMOTE_ADDR" => "127.0.0.1",
        "HTTP_X_FORWARDED_FOR" => "#{not_cloudflare}, 172.18.0.5",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("127.0.0.1")
    end

    it "skips only the one private hop our own proxy adds" do
      env = call_with(
        "REMOTE_ADDR" => "127.0.0.1",
        "HTTP_X_FORWARDED_FOR" => "#{cloudflare_edge}, 10.0.0.7, 172.18.0.5",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("127.0.0.1")
    end

    it "refuses a chain of nothing but private hops" do
      env = call_with(
        "REMOTE_ADDR" => "127.0.0.1",
        "HTTP_X_FORWARDED_FOR" => "10.0.0.1, 172.18.0.5",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("127.0.0.1")
    end

    it "leaves the request alone when there is no forwarded chain at all" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end
  end

  describe "malformed input" do
    it "ignores a CF-Connecting-IP that is not an IP address" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => cloudflare_edge,
        "HTTP_CF_CONNECTING_IP" => "not-an-ip"
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end

    it "ignores a blank CF-Connecting-IP" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => cloudflare_edge,
        "HTTP_CF_CONNECTING_IP" => "  "
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end

    it "passes the request through when the header is absent" do
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => cloudflare_edge
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end
  end

  describe "client-supplied Forwarded and Client-Ip headers" do
    it "drops both, whether or not the request came through Cloudflare" do
      [ cloudflare_edge, not_cloudflare ].each do |peer|
        env = call_with(
          "REMOTE_ADDR" => "172.17.0.3",
          "HTTP_X_FORWARDED_FOR" => peer,
          "HTTP_CF_CONNECTING_IP" => "203.0.113.9",
          "HTTP_FORWARDED" => "for=198.51.100.7",
          "HTTP_CLIENT_IP" => "198.51.100.8"
        )

        expect(env).not_to have_key("HTTP_FORWARDED")
        expect(env).not_to have_key("HTTP_CLIENT_IP")
      end
    end
  end
end

RSpec.describe "CloudflareRealIp in front of ActionDispatch::RemoteIp" do
  # What request.remote_ip reports, with the real RemoteIp middleware and its
  # spoofing check on, as production runs it.
  def remote_ip_for(headers)
    inner = ->(env) { [ 200, {}, [ ActionDispatch::Request.new(env).remote_ip.to_s ] ] }
    remote_ip = ActionDispatch::RemoteIp.new(inner, true, ActionDispatch::RemoteIp::TRUSTED_PROXIES)
    _, _, body = CloudflareRealIp.new(remote_ip).call(Rack::MockRequest.env_for("/", headers))
    body.first
  end

  it "reports the CF-Connecting-IP address for production's proxy chain" do
    expect(remote_ip_for(
      "REMOTE_ADDR" => "127.0.0.1",
      "HTTP_X_FORWARDED_FOR" => "162.158.1.1, 172.18.0.5",
      "HTTP_CF_CONNECTING_IP" => "203.0.113.42"
    )).to eq("203.0.113.42")
  end

  it "reports the CF-Connecting-IP address despite spoofed Forwarded and Client-Ip headers" do
    expect(remote_ip_for(
      "REMOTE_ADDR" => "127.0.0.1",
      "HTTP_X_FORWARDED_FOR" => "198.51.100.1, 162.158.1.1, 172.18.0.5",
      "HTTP_CF_CONNECTING_IP" => "203.0.113.42",
      "HTTP_FORWARDED" => "for=198.51.100.7",
      "HTTP_CLIENT_IP" => "198.51.100.8"
    )).to eq("203.0.113.42")
  end
end

RSpec.describe "Cloudflare real-IP middleware order" do
  it "runs before ActionDispatch::RemoteIp" do
    stack      = Rails.application.middleware.middlewares.map { |m| m.klass.to_s }
    cf_idx     = stack.index("CloudflareRealIp")
    remote_idx = stack.index("ActionDispatch::RemoteIp")

    expect(cf_idx).not_to be_nil, "CloudflareRealIp middleware not in stack"
    expect(remote_idx).not_to be_nil
    expect(cf_idx).to be < remote_idx
  end
end
