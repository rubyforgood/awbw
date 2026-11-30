require "rails_helper"

RSpec.describe Analytics::RegistrationActivityEvents do
  let(:registration) { create(:event_registration) }
  let(:visit) { create(:ahoy_visit) }

  def event(resource_type:, resource_id:, name:, attributes: {})
    create(:ahoy_event, visit: visit, name: name, resource_type: resource_type, resource_id: resource_id,
                        properties: { "resource_type" => resource_type, "resource_id" => resource_id, "attributes" => attributes })
  end

  describe "#change_log" do
    it "includes the registration's own events and its allocations" do
      own = event(resource_type: "EventRegistration", resource_id: registration.id, name: "update.event_registration")
      allocation = create(:allocation, allocatable: registration)
      paid = event(resource_type: "Allocation", resource_id: allocation.id, name: "create.allocation")

      expect(described_class.new(registration).change_log).to include(own, paid)
    end

    it "includes a deleted discount and its deleted allocation, found through the allocation's snapshot" do
      snapshot = { "allocatable_type" => "EventRegistration", "allocatable_id" => registration.id,
                   "source_type" => "Discount", "source_id" => 9_402 }
      created = event(resource_type: "Allocation", resource_id: 9_401, name: "create.allocation", attributes: snapshot)
      destroyed = event(resource_type: "Allocation", resource_id: 9_401, name: "destroy.allocation", attributes: snapshot)
      added = event(resource_type: "Discount", resource_id: 9_402, name: "create.discount")
      removed = event(resource_type: "Discount", resource_id: 9_402, name: "destroy.discount")

      expect(described_class.new(registration).change_log).to include(created, destroyed, added, removed)
    end

    it "includes its CE registrations' allocations, deleted ones too" do
      ce = create(:continuing_education_registration, event_registration: registration)
      allocation = create(:allocation, allocatable: ce)
      paid = event(resource_type: "Allocation", resource_id: allocation.id, name: "create.allocation")
      removed = event(resource_type: "Allocation", resource_id: 9_405, name: "destroy.allocation",
                      attributes: { "allocatable_type" => "ContinuingEducationRegistration", "allocatable_id" => ce.id })

      expect(described_class.new(registration).change_log).to include(paid, removed)
    end

    it "leaves out other registrations' money" do
      other = create(:event_registration)
      allocation = create(:allocation, allocatable: other)
      theirs = event(resource_type: "Allocation", resource_id: allocation.id, name: "create.allocation")
      gone = event(resource_type: "Allocation", resource_id: 9_403, name: "destroy.allocation",
                   attributes: { "allocatable_type" => "EventRegistration", "allocatable_id" => other.id,
                                 "source_type" => "Discount", "source_id" => 9_404 })
      discount = event(resource_type: "Discount", resource_id: 9_404, name: "destroy.discount")

      expect(described_class.new(registration).change_log).not_to include(theirs, gone, discount)
    end
  end
end
