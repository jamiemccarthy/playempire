require "rails_helper"

# Guards ShortExceptionFormatter, which writes production's log.
RSpec.describe "Logging of exceptions" do
  def raised
    yield
  rescue StandardError => e
    e
  end

  # The line's "exception", as BetterStack receives it.
  def logged(exception)
    log = SemanticLogger::Log.new("Spec", :error)
    log.assign(message: "failed", exception: exception)
    JSON.parse(ShortExceptionFormatter.new.call(log, SemanticLogger::Logger.processor.logger))["exception"]
  end

  it "keeps the app's three lines nearest the error, and leaves the exception alone" do
    original = raised { Integer("x") }
    original.set_backtrace([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "#{Rails.root}/app/b.rb:3", "/bundle/gems/c.rb:4",
                             "#{Rails.root}/lib/d.rb:5", "#{Rails.root}/app/e.rb:6", "#{Rails.root}/app/f.rb:7", "bin/rails:4" ])

    expect(logged(original)).to eq("name" => "ArgumentError", "message" => original.message,
                                   "stack_trace" => [ "app/b.rb:3", "lib/d.rb:5", "app/e.rb:6" ])
    expect(original.backtrace.size).to eq(8)
  end

  it "keeps the three lines nearest the error when none are the app's" do
    original = raised { Integer("x") }
    original.set_backtrace([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "/bundle/gems/c.rb:3", "bin/rails:4" ])

    expect(logged(original)["stack_trace"]).to eq([ "/bundle/gems/a.rb:1", "/ruby/lib/json.rb:2", "/bundle/gems/c.rb:3" ])
  end

  it "shortens every cause under an exception" do
    original = raised do
      Integer("x")
    rescue ArgumentError
      begin
        raise ActiveRecord::RecordNotFound, "Couldn't find Game"
      rescue ActiveRecord::RecordNotFound
        raise ActiveJob::DeserializationError
      end
    end

    result = logged(original)
    causes = [ result, result["cause"], result.dig("cause", "cause") ]

    expect(causes.pluck("name")).to eq(%w[ActiveJob::DeserializationError ActiveRecord::RecordNotFound ArgumentError])
    expect(causes.map { |cause| cause["stack_trace"].size }).to all(be_between(1, 3))
    expect(original.cause.cause.backtrace.size).to be > 3
  end

  # ActionView::Template::Error reads its backtrace from the error it wraps.
  it "shortens an error raised in a page template" do
    original = raised { ApplicationController.renderer.render(inline: "<%= Integer('x') %>") }

    result = logged(original)

    expect(result["name"]).to eq("ActionView::Template::Error")
    expect(result["stack_trace"].size).to be_between(1, 3)
    expect(result.dig("cause", "stack_trace").size).to be_between(1, 3)
    expect(original.backtrace.size).to be > 3
  end

  it "logs an exception that was never raised, and a line with no exception" do
    expect(logged(RuntimeError.new("boom"))).to eq("name" => "RuntimeError", "message" => "boom", "stack_trace" => nil)
    expect(logged(nil)).to be_nil
  end

  it "keeps only the name and message of a page or record that wasn't found" do
    [ ActionController::RoutingError, ActiveRecord::RecordNotFound ].each do |not_found|
      original = raised do
        Integer("x")
      rescue ArgumentError
        raise not_found, "missing"
      end

      expect(original.cause).to be_an(ArgumentError)
      expect(logged(original)).to eq("name" => not_found.name, "message" => "missing")
    end
  end
end
