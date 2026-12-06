require "rails_helper"

RSpec.describe GrantPeriodBackfill do
  let(:connection) { ActiveRecord::Base.connection }
  let(:user) { create(:user) }

  # Grants as they stood before periods: money on the grant row, scholarships on grant_id.
  def legacy_grant(amount_cents:, received_on: "2026-01-05")
    grant = create(:grant, periods_count: 0, tasks: "Send a report")
    connection.update("UPDATE grants SET amount_cents = #{amount_cents}, funds_received_on = '#{received_on}' WHERE id = #{grant.id}")
    grant
  end

  def legacy_scholarship(grant)
    scholarship = create(:scholarship)
    connection.update("UPDATE scholarships SET grant_id = #{grant.id} WHERE id = #{scholarship.id}")
    scholarship
  end

  let!(:grant) { legacy_grant(amount_cents: 500_000) }
  let!(:scholarship) { legacy_scholarship(grant) }

  it "reports what it would do and writes nothing on a dry run" do
    results = described_class.new(dry_run: true, user:).call.results

    expect(results[:periods].sole).to include("id" => grant.id, "amount_cents" => 500_000, "scholarships" => 1)
    expect(results[:scholarships_moved]).to eq(1)
    expect(GrantPeriod.count).to eq(0)
  end

  it "gives the grant a first period with its money, dates and terms, and moves its scholarships" do
    described_class.new(dry_run: false, user:).call

    period = grant.grant_periods.sole
    expect(period).to have_attributes(amount_cents: 500_000, funds_received_on: Date.new(2026, 1, 5), tasks: "Send a report", updated_by: user)
    expect(scholarship.reload.grant_period).to eq(period)
    expect(Ahoy::Event.where(name: "autochange.grant_period").sole.properties).to include("count" => 1, "scholarships_moved" => 1)
  end

  it "changes nothing on a second run" do
    described_class.new(dry_run: false, user:).call

    expect { described_class.new(dry_run: false, user:).call }.not_to change(GrantPeriod, :count)
    expect(Ahoy::Event.where(name: "autochange.grant_period").count).to eq(1)
  end

  it "lists, and leaves alone, a grant that already has a period" do
    create(:grant_period, grant:)

    results = described_class.new(dry_run: false, user:).call.results

    expect(results[:periods]).to be_empty
    expect(results[:for_a_look]).to eq(grant.id => 1)
    expect(scholarship.reload.grant_period).to be_nil
  end
end
