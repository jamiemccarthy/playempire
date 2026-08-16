class CloudflareRealIp
  HEADER = "HTTP_CF_CONNECTING_IP".freeze

  def initialize(app)
    @app = app
  end

  def call(env)
    if (real_ip = env[HEADER]) && !real_ip.empty?
      env["REMOTE_ADDR"] = real_ip
      # Also rewrite X-Forwarded-For so ActionDispatch::RemoteIp (which processes
      # the XFF chain rather than REMOTE_ADDR) also sees the real client IP.
      # Kamal-proxy appends the Cloudflare edge IP to XFF; without this,
      # request.remote_ip returns that edge IP instead of the user's IP.
      env["HTTP_X_FORWARDED_FOR"] = real_ip
    end
    @app.call(env)
  end
end
