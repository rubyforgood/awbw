# frozen_string_literal: true

require "rails_helper"

RSpec.describe AddressDeduper do
  let(:person) { create(:person) }

  def address(primary: false, **overrides)
    attrs = {
      street_address: "1 Main St", city: "Springfield", state: "CA",
      zip_code: "90001", country: "USA", county: "LA", district: nil,
      address_type: "work", locality: "LA City"
    }.merge(overrides)
    create(:address, addressable: person, primary: primary, **attrs)
  end

  it "merges identical addresses into one" do
    keep = address
    dup = address

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ keep.id ])
    expect(Address.exists?(dup.id)).to be false
  end

  it "folds a legacy untyped address into one that now says unknown" do
    keep = address(address_type: Address::UNKNOWN_CONTACT_TYPE)
    legacy = address(address_type: Address::UNKNOWN_CONTACT_TYPE)
    legacy.update_columns(address_type: nil)

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ keep.id ])
  end

  it "merges an address spelled differently but naming the same place" do
    keep = address(street_address: "1 Main Street", state: "California", zip_code: "90001-1234")
    dup = address(street_address: "1 Main St.")

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ keep.id ])
    expect(Address.exists?(dup.id)).to be false
  end

  it "merges a copy missing its ZIP into the fuller address" do
    address(zip_code: "")
    full = address

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ full.id ])
  end

  it "keeps the copy recording the most, ahead of the primary and the oldest" do
    address(primary: true)
    fuller = address(phone: "555-1000", la_city_council_district: 4)

    described_class.merge_duplicates(person)

    expect(person.addresses.reload.pluck(:id)).to eq([ fuller.id ])
    expect(fuller.reload.primary?).to be true
  end

  it "fills the kept copy's blanks from an inactive copy that recorded more" do
    keep = address(zip_code: "")
    address(inactive: true, phone: "555-9000")

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ keep.id ])
    expect(keep.reload).to have_attributes(zip_code: "90001", phone: "555-9000")
  end

  it "merges a copy missing only its unit or direction into the one fuller copy" do
    full = address(street_address: "1 N Main St, Suite 4")
    address(street_address: "1 Main St")
    address(street_address: "1 North Main Street")
    address(street_address: "1 Main St Ste. 4")

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ full.id ])
  end

  it "leaves a copy with no unit alone when the owner has several units at that street" do
    address(street_address: "236 W Mountain St")
    address(street_address: "236 W Mountain St Suite 106")
    address(street_address: "236 W Mountain St Suite 113")

    described_class.new(person).call

    expect(person.addresses.reload.count).to eq(3)
  end

  it "keeps different units and opposite directions apart" do
    address(street_address: "1 N Main St")
    address(street_address: "1 S Main St")
    address(street_address: "1 N Main St #2")
    address(street_address: "1 N Main St #3")

    described_class.new(person).call

    expect(person.addresses.reload.count).to eq(4)
  end

  it "names the kept address on each merged copy's delete event" do
    keep = address
    merged = address

    Current.set(source: "address_dedupe") { described_class.new(person).call }

    destroyed = Analytics::LifecycleBuffer.store.find { |payload| payload[:name] == "destroy.address" }
    expect(destroyed[:properties]).to include(merged_into_type: "Address", merged_into_id: keep.id, resource_id: merged.id)
  ensure
    Analytics::LifecycleBuffer.store.clear
  end

  it "fills an unknown locality on the survivor from the merged copy" do
    keep = address(locality: "Unknown")
    address(inactive: true)

    described_class.new(person).call

    expect(keep.reload.locality).to eq("LA City")
  end

  it "leaves a less complete copy alone when it fits more than one address" do
    address(street_address: "")
    address(street_address: "1 Main St")
    address(street_address: "2 Other St")

    described_class.new(person).call

    expect(person.addresses.reload.count).to eq(3)
  end

  it "merges a chain of less complete copies onto the fullest one" do
    full = address
    address(zip_code: "")
    address(zip_code: "", street_address: "")

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ full.id ])
  end

  it "keeps addresses of different types apart" do
    address(address_type: "work")
    address(address_type: "mailing")

    described_class.new(person).call

    expect(person.addresses.reload.count).to eq(2)
  end

  it "merges a personal and a mailing copy of one place into a mailing address" do
    address(address_type: "personal", phone: "555-1000")
    address(address_type: "mailing")

    described_class.new(person).call

    expect(person.addresses.reload.map(&:address_type)).to eq([ "mailing" ])
  end

  it "keeps a mailing survivor mailing when a personal copy merges into it" do
    keep = address(address_type: "mailing", phone: "555-1000")
    address(address_type: "personal")

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ keep.id ])
    expect(keep.reload.address_type).to eq("mailing")
  end

  it "keeps addresses that differ in any detail" do
    address
    address(street_address: "2 Other St")

    described_class.new(person).call

    expect(person.addresses.reload.count).to eq(2)
  end

  it "repoints a merged address's contact methods onto the survivor" do
    keep = address
    dup = address
    method = create(:contact_method, contactable: person, address: dup)

    described_class.new(person).call

    expect(method.reload.address_id).to eq(keep.id)
  end

  it "keeps the invoice-address flag when the copy carrying it merges away" do
    keep = address
    address(inactive: true, invoice_address: true)

    described_class.new(person).call

    expect(keep.reload.invoice_address).to be true
  end

  it "keeps a single primary matching the given signature and demotes the rest" do
    keep = address(primary: true)
    other = address(street_address: "2 Other St", primary: true)

    described_class.new(person, primary_signature: described_class.signature(keep)).call

    expect(keep.reload.primary?).to be true
    expect(other.reload.primary?).to be false
  end

  it "merges into the active copy when an older duplicate is inactive" do
    inactive = address(inactive: true)
    active = address

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ active.id ])
    expect(person.addresses.active.count).to eq(1)
    expect(Address.exists?(inactive.id)).to be false
  end

  it "merges into the primary copy when the duplicate is not primary" do
    plain = address
    primary = address(primary: true)

    described_class.new(person).call

    expect(person.addresses.reload.pluck(:id)).to eq([ primary.id ])
    expect(Address.exists?(plain.id)).to be false
  end

  it "carries a merged address's phone onto a survivor that has none" do
    keep = address
    address(inactive: true, phone: "555-9000")

    described_class.new(person).call

    expect(keep.reload.phone).to eq("555-9000")
  end

  it "keeps every FileMaker code the merged addresses carried" do
    keep = address(filemaker_code: "12")
    address(filemaker_code: "7, 30")

    described_class.new(person).call

    expect(keep.reload.filemaker_code).to eq("12, 30, 7")
  end

  it "leaves the survivor's own phone alone when the duplicate also has one" do
    keep = address(phone: "555-1000")
    address(phone: "555-9000")

    described_class.new(person).call

    expect(keep.reload.phone).to eq("555-1000")
  end

  it "carries a merged address's geocoded districts onto a survivor that has none" do
    keep = address(la_city_council_district: nil, la_service_planning_area: nil, la_supervisorial_district: nil)
    address(inactive: true, la_city_council_district: 4, la_service_planning_area: 2, la_supervisorial_district: 3)

    described_class.new(person).call

    expect(keep.reload.la_city_council_district).to eq(4)
    expect(keep.la_service_planning_area).to eq(2)
    expect(keep.la_supervisorial_district).to eq(3)
  end

  it "leaves two partial copies alone once the address that linked them is marked apart" do
    full = address
    no_street = address(street_address: "")
    no_zip = address(zip_code: "")
    expect(described_class.matching_sets([ full, no_street, no_zip ]).size).to eq(1)

    NotDuplicatePair.mark!([ full, no_street ])
    NotDuplicatePair.mark!([ full, no_zip ])

    expect(described_class.matching_sets([ full, no_street, no_zip ])).to contain_exactly([ full ], [ no_street ], [ no_zip ])
  end

  it "keeps addresses marked as not duplicates apart while merging the rest" do
    keep = address
    apart = address
    extra = address
    NotDuplicatePair.mark!([ keep, apart ])

    described_class.new(person).call

    expect(person.addresses.reload).to contain_exactly(keep, apart)
    expect(Address.exists?(extra.id)).to be(false)
  end

  describe ".merge_duplicates" do
    it "keeps the owner's primary when its copy merges into an active duplicate" do
      address(primary: true, inactive: true)
      active = address
      address(street_address: "2 Other St")

      described_class.merge_duplicates(person)

      expect(person.addresses.reload.where(primary: true)).to eq([ active ])
    end
  end
end
