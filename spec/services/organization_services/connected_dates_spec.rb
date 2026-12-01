# frozen_string_literal: true

require "rails_helper"

RSpec.describe OrganizationServices::ConnectedDates do
  def result(organization)
    described_class.new.result_for(organization.reload)
  end

  let(:organization) { create(:organization, filemaker_code: "ORG00001, P0001") }

  it "takes the earliest Rolodex contact before any other source" do
    FmRolodex.create!(fm_id: "R1", data: { "OrgID" => "ORG00001", "DateEntered" => "2009-04-02 00:00:00" })
    FmRolodex.create!(fm_id: "R2", data: { "OrgID" => "ORG00001", "DateEntered" => "2005-06-01 00:00:00" })
    FmProject.create!(fm_id: "P0001", data: { "DateEntered" => "2003-01-01 00:00:00" })

    expect(result(organization)).to have_attributes(date: Date.new(2005, 6, 1), source: :rolodex)
  end

  it "skips a bulk-load day and moves to the next source" do
    FmOrganization.create!(fm_id: "ORG00001", data: { "CreationDate" => "2016-01-27 00:00:00" })
    FmService.create!(fm_id: "S1", data: { "ProjectID" => "P0001", "Year" => "2011", "Month" => "3" })

    expect(result(organization)).to have_attributes(date: Date.new(2011, 3, 1), source: :monthly_report)
  end

  it "skips a mis-keyed year from before AWBW existed" do
    FmProject.create!(fm_id: "P0001", data: { "StartDate" => "7/17/0012" })
    create(:affiliation, organization:, start_date: Date.new(2014, 2, 1))
    organization.update_column(:created_at, Time.zone.local(2016, 1, 28))

    expect(result(organization)).to have_attributes(date: Date.new(2014, 2, 1), source: :affiliation)
  end

  it "falls back to when the portal record was created" do
    organization.update_column(:created_at, Time.zone.local(2019, 5, 6))

    expect(result(organization)).to have_attributes(date: Date.new(2019, 5, 6), source: :portal_created)
  end

  it "is nil when nothing credible is on file" do
    organization.update_column(:created_at, Time.zone.local(2016, 1, 28))

    expect(result(organization)).to be_nil
  end
end
