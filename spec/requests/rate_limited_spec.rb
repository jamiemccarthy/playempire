require "rails_helper"

RSpec.describe "ErrorsController#rate_limited", type: :request do
  it "renders a friendly 429 page" do
    get rate_limited_path
    expect(response).to have_http_status(:too_many_requests)
    expect(response.body).to include("Too many tries")
  end
end
