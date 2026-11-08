require_relative "../../gateway/lib/empire"

RSpec.describe Empire::DistributionView do
  def batch(text)
    lines = text.each_line(chomp: true).map { |line| { kind: :data, runs: Empire::Protocol.decode_text(line) } }
    { lines: lines, prompt: { type: :command, minutes: 30, btus: 500 }, discarded: nil }
  end

  def sect(x, y, xdist, ydist)
    { xloc: x, yloc: y, xdist: xdist, ydist: ydist }
  end

  let(:session) { instance_double(Empire::Session) }

  # R-129
  describe ".routes" do
    it "asks bestpath from each sector with a distribution center elsewhere to that center" do
      allow(session).to receive(:run).with("bestpath 2,0 0,0")
        .and_return(batch("Best path from 2,0 to 0,0 is ggh (cost 0.400)"))
      allow(session).to receive(:run).with("bestpath 4,0 0,0")
        .and_return(batch("No owned path from 4,0 to 0,0 exists!"))

      routes = described_class.routes([ sect(0, 0, 0, 0), sect(2, 0, 0, 0), sect(4, 0, 0, 0) ], session)

      expect(routes).to eq([
        { x: 2, y: 0, dist_x: 0, dist_y: 0, path: "ggh" },
        { x: 4, y: 0, dist_x: 0, dist_y: 0, path: nil }
      ])
      expect(session).to have_received(:run).twice
    end

    it "gives no path for one too long for Empire to print whole" do
      allow(session).to receive(:run).with("bestpath 2,0 0,0")
        .and_return(batch("Best path from 2,0 to 0,0 is gggg... (cost 9.000)"))

      expect(described_class.routes([ sect(2, 0, 0, 0) ], session)).to eq([ { x: 2, y: 0, dist_x: 0, dist_y: 0, path: nil } ])
    end

    it "asks about no more than MAX_ROUTES sectors" do
      stub_const("Empire::DistributionView::MAX_ROUTES", 1)
      allow(session).to receive(:run).and_return(batch("Best path from 2,0 to 0,0 is gh (cost 0.200)"))

      routes = described_class.routes([ sect(2, 0, 0, 0), sect(4, 0, 0, 0) ], session)

      expect(routes.size).to eq(1)
      expect(session).to have_received(:run).once
    end
  end
end
