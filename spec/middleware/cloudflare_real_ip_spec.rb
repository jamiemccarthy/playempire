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

  # 162.158.0.0/15 is a published Cloudflare range; 198.51.100.4 is
  # TEST-NET-2, which is not.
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
    it "looks past our own proxies' private addresses at the end of the chain" do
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
      # The attacker controls what they send; kamal-proxy still appends the
      # address it saw, so the real peer stays last.
      env = call_with(
        "REMOTE_ADDR" => "172.17.0.3",
        "HTTP_X_FORWARDED_FOR" => "#{cloudflare_edge}, #{not_cloudflare}",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("172.17.0.3")
    end

    it "refuses a direct connection even behind our own proxies' private hops" do
      env = call_with(
        "REMOTE_ADDR" => "127.0.0.1",
        "HTTP_X_FORWARDED_FOR" => "#{not_cloudflare}, 172.18.0.5",
        "HTTP_CF_CONNECTING_IP" => "203.0.113.9"
      )

      expect(env["REMOTE_ADDR"]).to eq("127.0.0.1")
    end

    it "skips only the one private hop our own proxies add" do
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

    it "ignores an empty CF-Connecting-IP" do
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
end
