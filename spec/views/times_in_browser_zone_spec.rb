require "rails_helper"

# Every page shows a time through local_time_tag (or nation_timestamp), which
# the browser rewrites into the viewer's zone. A view that formats a time
# itself would show the server's zone instead. Mail has no browser, so mailer
# views are left out, and the generated manual pages hold no times.
RSpec.describe "Times on pages", type: :view do
  # R-113
  it "are never formatted in a view" do
    offenders = Rails.root.glob("app/views/**/*.erb")
      .reject { |path| path.to_s.match?(%r{/app/views/(\w+_mailer|manual/pages)/}) }
      .flat_map do |path|
        path.readlines.each_with_index.filter_map do |line, index|
          "#{path.relative_path_from(Rails.root)}:#{index + 1}" if line.match?(/\.(strftime|getlocal|localtime)\b/)
        end
      end

    expect(offenders).to eq([])
  end
end
