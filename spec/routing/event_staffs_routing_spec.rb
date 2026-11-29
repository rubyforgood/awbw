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

  it "routes to #edit" do
    expect(get: "/event_staffs/1/edit").to route_to("event_staffs#edit", id: "1")
  end

  it "routes to #update" do
    expect(patch: "/event_staffs/1").to route_to("event_staffs#update", id: "1")
  end

  it "routes to #destroy" do
    expect(delete: "/event_staffs/1").to route_to("event_staffs#destroy", id: "1")
  end
end
