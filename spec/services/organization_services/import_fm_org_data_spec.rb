# frozen_string_literal: true

require "rails_helper"

RSpec.describe OrganizationServices::ImportFmOrgData do
  def fm_organization(fm_id, **data)
    FmOrganization.create!(fm_id:, data: { "OrgName" => "Harbor House" }.merge(data.stringify_keys))
  end

  def project(fm_id, org_id, **data)
    FmProject.create!(fm_id:, data: { "OrgID" => org_id, "ProjectName" => "Harbor House Art Program" }.merge(data.stringify_keys))
  end

  def fm_address(fm_id, org_id, **data)
    FmAddress.create!(fm_id:, data: { "OrgID" => org_id, "AddrsLine1" => "1 Main St", "AddrsCity" => "Pasadena",
                                      "AddrsState" => "CA", "AddrsType" => "Work" }.merge(data.stringify_keys))
  end

  it "fills a coded organization's blanks, addresses, phones and email from its rows" do
    organization = create(:organization, name: "Harbor House", filemaker_code: "ORG00001, P0001", website_url: nil)
    fm_organization("ORG00001", Website: "harbor.example.org", OrgType: "Nonprofit")
    project("P0001", "ORG00001", City: "Pasadena", State: "CA", District: "4")
    fm_address("101", "ORG00001", AddrsType: "Mailing")
    FmPhoneNumber.create!(fm_id: "201", data: { "OrgID" => "ORG00001", "PhoneNumber" => "626-555-0100" })
    FmEmailAddress.create!(fm_id: "301", data: { "OrgID" => "ORG00001", "EmailAddress" => "hello@harbor.example.org" })

    import = described_class.new.call

    organization.reload
    expect(organization).to have_attributes(website_url: "harbor.example.org", organization_type: "501c3/nonprofit",
                                            email: "hello@harbor.example.org")
    expect(organization.addresses.sole).to have_attributes(street_address: "1 Main St", city: "Pasadena", filemaker_code: "101",
                                                           address_type: "work", invoice_address: true, district: "4")
    expect(organization.contact_methods.sole).to have_attributes(value: "626-555-0100", filemaker_code: "201")
    expect(import.results[:filled].size).to eq(1)
  end

  it "creates, nests and folds nothing, and leaves uncoded rows alone" do
    create(:organization, name: "Harbor House", filemaker_code: "ORG00001")
    fm_organization("ORG00001", ParentID: "ORG00002")
    fm_organization("ORG00002", OrgName: "Parent Org")
    fm_organization("ORG00003", OrgName: "Not In The Portal")

    expect { described_class.new.call }.not_to change(Organization, :count)
    expect(Organization.sole.parent_id).to be_nil
  end

  it "keeps the portal's value where FileMaker differs, noting it in the report and as a comment" do
    create(:organization, name: "Harbor House", filemaker_code: "ORG00001", website_url: "portal.example.org")
    fm_organization("ORG00001", Website: "harbor.example.org")

    import = described_class.new.call

    expect(Organization.sole.website_url).to eq("portal.example.org")
    expect(import.differences.sole).to include("kept “portal.example.org”", "harbor.example.org")
    expect(Comment.sole).to have_attributes(commentable: Organization.sole)
    expect(Comment.sole.body).to include("FileMaker organization ORG00001", "harbor.example.org")
  end

  it "doesn't add an address the organization already holds, giving it the row's code" do
    organization = create(:organization, name: "Harbor House", filemaker_code: "ORG00001")
    create(:address, addressable: organization, street_address: "1 Main St", city: "Pasadena", state: "CA")
    fm_organization("ORG00001")
    fm_address("101", "ORG00001")

    described_class.new.call
    described_class.new.call

    expect(organization.addresses.reload.sole.filemaker_code).to eq("101")
  end

  it "fills only the organization FileMaker means when several carry a code" do
    meant = create(:organization, name: "Harbor House", filemaker_code: "ORG00001")
    other = create(:organization, name: "Something Else Entirely", filemaker_code: "ORG00001")
    fm_organization("ORG00001")
    fm_address("101", "ORG00001")

    import = described_class.new.call

    expect(meant.addresses.count).to eq(1)
    expect(other.addresses.count).to eq(0)
    expect(import.shared_codes.sole).to start_with("ORG00001")
  end

  it "fills nothing from rows retired or left nameless in FileMaker" do
    organization = create(:organization, name: "Harbor House", filemaker_code: "ORG05758, P1630")
    fm_organization("ORG05758", OrgName: "", Website: "nameless.example.org")
    project("P1630", "ORG05758", ProjectName: "DELETE", Description: "Retired")
    fm_address("101", "ORG05758")

    import = described_class.new.call

    expect(organization.reload).to have_attributes(website_url: nil, description: nil)
    expect(organization.addresses).to be_empty
    expect(import.results[:skipped].sole).to include("retired or nameless", "ORG05758", "P1630")
  end

  it "still fills from a retired duplicate, which stands for the organization it duplicated" do
    organization = create(:organization, name: "Harbor House", filemaker_code: "ORG02183")
    fm_organization("ORG02183", OrgName: "Harbor House DO NOT USE", Website: "harbor.example.org")

    described_class.new.call

    expect(organization.reload.website_url).to eq("harbor.example.org")
  end

  it "fills the organization named as the shared code is, over one answering to another of its codes" do
    other = create(:organization, name: "1736 Family Crisis Center", filemaker_code: "ORG00005, ORG04485")
    meant = create(:organization, name: "Family Justice Center of Stanislaus", filemaker_code: "ORG04485")
    fm_organization("ORG00005", OrgName: "1736 Family Crisis Center")
    fm_organization("ORG04485", OrgName: "Family Justice Center of Stanislaus")
    fm_address("101", "ORG04485")

    import = described_class.new.call

    expect(meant.addresses.count).to eq(1)
    expect(other.addresses.count).to eq(0)
    expect(import.shared_codes.sole).to include("ORG04485", "filled ##{meant.id}")
  end

  it "fills none of the organizations sharing a code when several answer to it" do
    first = create(:organization, name: "Margaret Lesher Centers", filemaker_code: "ORG00820, P0233")
    second = create(:organization, name: "Esperanza United", filemaker_code: "ORG00820, P0258")
    fm_organization("ORG00820", OrgName: "Casa de Esperanza")
    project("P0233", "ORG00820", ProjectName: "Margaret Lesher Centers")
    project("P0258", "ORG00820", ProjectName: "Esperanza United")
    fm_address("101", "ORG00820")

    import = described_class.new.call

    expect(first.addresses.count + second.addresses.count).to eq(0)
    expect(import.shared_codes.sole).to include("ORG00820", "filled none")
  end

  it "fills the only organization answering to a shared code when none is named as it" do
    meant = create(:organization, name: "YWCA Glendale and Pasadena", filemaker_code: "ORG05689, P0061")
    other = create(:organization, name: "Leftover Org", filemaker_code: "P0061")
    fm_organization("ORG05689", OrgName: "YWCA Glendale and Pasadena")
    project("P0061", "ORG05689", ProjectName: "YWCA Glendale - Sunrise Village")
    fm_address("101", "P0061")

    described_class.new.call

    expect(meant.addresses.count).to eq(1)
    expect(other.addresses.count).to eq(0)
  end

  it "reads only the organizations carrying a named code" do
    named = create(:organization, name: "Harbor House", filemaker_code: "ORG00001")
    unnamed = create(:organization, name: "Second Org", filemaker_code: "ORG00002")
    fm_organization("ORG00001")
    fm_organization("ORG00002", OrgName: "Second Org")
    fm_address("101", "ORG00001")
    fm_address("102", "ORG00002")

    described_class.new(fm_ids: [ "ORG00001" ]).call

    expect(named.addresses.count).to eq(1)
    expect(unnamed.addresses.count).to eq(0)
  end

  it "rolls back each batch on a dry run, still reporting what it would fill" do
    organization = create(:organization, name: "Harbor House", filemaker_code: "ORG00001", website_url: nil)
    fm_organization("ORG00001", Website: "harbor.example.org")
    fm_address("101", "ORG00001")

    import = described_class.new(dry_run: true)
    expect(import.rolls_back_each_batch?).to be(true)
    import.call

    expect(import.results[:filled].size).to eq(1)
    expect(organization.reload.website_url).to be_nil
    expect(organization.addresses).to be_empty
  end
end
