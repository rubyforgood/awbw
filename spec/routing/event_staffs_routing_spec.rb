require "rails_helper"

RSpec.describe EventStaffsController, type: :routing do
  it "routes to #index" do
    expect(get: "/event_staffs").to route_to("event_staffs#index")
  end

  it "routes to #new" do
    expect(get: "/event_staffs/new").to route_to("event_staffs#new")
  end

  it "routes to #create" do
    expect(post: "/event_staffs").to route_to("event_staffs#create")
  end
end
