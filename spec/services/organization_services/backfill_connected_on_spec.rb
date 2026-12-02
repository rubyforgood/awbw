# frozen_string_literal: true

require "rails_helper"

RSpec.describe OrganizationServices::BackfillConnectedOn do
  let!(:blank) { create(:organization, filemaker_code: "P0001").tap { |organization| organization.update_column(:connected_on, nil) } }
  let!(:dated) { create(:organization, connected_on: Date.new(2001, 1, 1)) }

  before { FmProject.create!(fm_id: "P0001", data: { "DateEntered" => "2004-08-09 00:00:00" }) }

  it "reports without writing on a dry run" do
    results = described_class.new.call.results

    expect(results[:filled]).to eq({ project_entered: 1 })
    expect(blank.reload.connected_on).to be_nil
  end

  it "fills only blank dates on a real run" do
    described_class.new(dry_run: false).call

    expect(blank.reload.connected_on).to eq(Date.new(2004, 8, 9))
    expect(dated.reload.connected_on).to eq(Date.new(2001, 1, 1))
  end
end
