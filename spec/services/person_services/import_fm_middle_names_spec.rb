# frozen_string_literal: true

require "rails_helper"

RSpec.describe PersonServices::ImportFmMiddleNames do
  def rolodex(fm_id, middle_name)
    FmRolodex.create!(fm_id:, data: { "FirstName" => "Ada", "MiddleName" => middle_name, "LastName" => "Lovelace" })
  end

  let!(:blank) { create(:person, filemaker_code: "00001") }

  before do
    rolodex("00001", " Augusta ")
    rolodex("00002", "Byron")
    rolodex("00003", "Mae")
    rolodex("00004", "")
  end

  it "reports without writing on a dry run" do
    results = described_class.new.call.results

    expect(results[:filled][:count]).to eq(1)
    expect(blank.reload.middle_name).to be_nil
  end

  it "fills a blank middle name on a real run" do
    described_class.new(dry_run: false).call

    expect(blank.reload.middle_name).to eq("Augusta")
  end

  it "reports, without applying, rows that disagree and middle names already held" do
    conflicting = create(:person, filemaker_code: "00002, 00003")
    held = create(:person, filemaker_code: "00002", middle_name: "Gordon")

    results = described_class.new(dry_run: false).call.results

    expect(results[:conflicting][:count]).to eq(1)
    expect(results[:kept][:count]).to eq(1)
    expect(conflicting.reload.middle_name).to be_nil
    expect(held.reload.middle_name).to eq("Gordon")
  end

  it "reports, without applying, a nickname typed into the middle name" do
    rolodex("00005", "(Liz)")
    nickname = create(:person, filemaker_code: "00005")

    results = described_class.new(dry_run: false).call.results

    expect(results[:nickname][:count]).to eq(1)
    expect(nickname.reload.middle_name).to be_nil
  end

  it "fills the middle name when a nickname sits on another of the person's rows" do
    rolodex("00005", "(Liz)")
    blank.update!(filemaker_code: "00001, 00005")

    described_class.new(dry_run: false).call

    expect(blank.reload.middle_name).to eq("Augusta")
  end

  it "reports, without applying, a middle name already used as their other first name" do
    rolodex("00005", "Patricia")
    patty = create(:person, first_name: "Patty", legal_first_name: "Patricia", filemaker_code: "00005")

    results = described_class.new(dry_run: false).call.results

    expect(results[:other_name_field][:count]).to eq(1)
    expect(patty.reload.middle_name).to be_nil
  end

  it "skips people whose rows hold no middle name" do
    no_middle = create(:person, filemaker_code: "00004")

    results = described_class.new(dry_run: false).call.results

    expect(results.values.sum { |outcome| outcome[:count] }).to eq(1)
    expect(no_middle.reload.middle_name).to be_nil
  end

  it "reports, without applying, a middle name that's already part of the last name" do
    rolodex("00006", "Brito")
    brito = create(:person, last_name: "Brito Greene", filemaker_code: "00006")

    results = described_class.new(dry_run: false).call.results

    expect(results[:in_last_name][:count]).to eq(1)
    expect(brito.reload.middle_name).to be_nil
  end

  it "treats a value wrapped in quotes or backticks as a nickname and keeps a lone okina or apostrophe" do
    { "00006" => "“JC”", "00007" => "'Liz'", "00008" => "`Kai`", "00009" => "Ka`iulani", "00010" => "D'Arcy" }
      .each { |fm_id, middle_name| rolodex(fm_id, middle_name) }
    people = %w[00006 00007 00008 00009 00010].index_with { |code| create(:person, filemaker_code: code) }

    described_class.new(dry_run: false).call

    expect(people.transform_values { |person| person.reload.middle_name })
      .to eq("00006" => nil, "00007" => nil, "00008" => nil, "00009" => "Ka`iulani", "00010" => "D'Arcy")
  end

  it "leaves people on the skip list alone" do
    rolodex("00006", "X")
    skipped = create(:person, filemaker_code: "00006")

    results = described_class.new(dry_run: false, skip: [ "00006" ]).call.results

    expect(results[:skipped][:count]).to eq(1)
    expect(skipped.reload.middle_name).to be_nil
  end

  it "gives a bare initial its period" do
    rolodex("00006", "A")
    initial = create(:person, filemaker_code: "00006")

    described_class.new(dry_run: false).call

    expect(initial.reload.middle_name).to eq("A.")
  end

  it "saves each fill as the actor's edit, with an activity entry per person" do
    actor = create(:user)

    described_class.new(dry_run: false, actor:).call

    expect(blank.reload.updated_by_id).to eq(actor.id)
    entry = Ahoy::Event.where(name: "update.person", resource_id: blank.id).sole
    expect(entry.user_id).to eq(actor.id)
    expect(entry.properties["changes"]["middle_name"]).to eq({ "before" => nil, "after" => "Augusta" })
    expect(Ahoy::Event.find_by!(name: "backfill.person_middle_name").user_id).to eq(actor.id)
  end
end
