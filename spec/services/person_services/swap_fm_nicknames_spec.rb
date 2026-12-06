# frozen_string_literal: true

require "rails_helper"

RSpec.describe PersonServices::SwapFmNicknames do
  def rolodex(fm_id, first_name, middle_name)
    FmRolodex.create!(fm_id:, data: { "FirstName" => first_name, "MiddleName" => middle_name, "LastName" => "Lovelace" })
  end

  def person(code, first_name, **attributes)
    create(:person, first_name:, last_name: "Lovelace", filemaker_code: code, **attributes)
  end

  def outcome_for(service, person)
    service.changes.find { |change| change.person.id == person.id }&.outcome
  end

  it "reports without writing on a dry run" do
    rolodex("00001", "Patricia", "(Patty)")
    patricia = person("00001", "Patricia")

    service = described_class.new.call

    expect(outcome_for(service, patricia)).to eq(:swap)
    expect(patricia.reload.first_name).to eq("Patricia")
  end

  it "makes the nickname the first name and FileMaker's first name the other first name" do
    rolodex("00001", "Patricia", "(Patty)")
    rolodex("00002", "James", "\"JC\"")
    rolodex("00003", "Elizabeth", "'Liz'")
    rolodex("00004", "Kailani", "Ka`i")
    patricia = person("00001", "Patricia")
    james = person("00002", "James")
    elizabeth = person("00003", "Elizabeth")
    kailani = person("00004", "Kailani")

    described_class.new(dry_run: false).call

    expect(patricia.reload).to have_attributes(first_name: "Patty", legal_first_name: "Patricia")
    expect(james.reload).to have_attributes(first_name: "JC", legal_first_name: "James")
    expect(elizabeth.reload).to have_attributes(first_name: "Liz", legal_first_name: "Elizabeth")
    expect(kailani.reload).to have_attributes(first_name: "Kailani", legal_first_name: nil)
  end

  it "saves each change as the actor's edit, with an activity entry per person" do
    rolodex("00001", "Patricia", "(Patty)")
    patricia = person("00001", "Patricia")
    actor = create(:user)

    described_class.new(dry_run: false, actor:).call

    expect(patricia.reload.updated_by_id).to eq(actor.id)
    entry = Ahoy::Event.where(name: "update.person", resource_id: patricia.id).sole
    expect(entry.user_id).to eq(actor.id)
    expect(entry.properties["changes"]["first_name"]).to eq({ "before" => "Patricia", "after" => "Patty" })
    expect(Ahoy::Event.find_by!(name: "backfill.person_fm_nickname_swap").user_id).to eq(actor.id)
  end

  it "reports a value the save would drop as a repeat of the first name" do
    rolodex("00001", "Tina", "(Tina)")
    tina = person("00001", "Tina")

    service = described_class.new(dry_run: false, other_name: [ "00001" ]).call

    expect(service.changes.sole).to have_attributes(outcome: :skipped, reason: /would be dropped/)
    expect(tina.reload.legal_first_name).to be_nil
  end

  it "swaps a nickname someone put in other first name" do
    rolodex("00001", "Elizabeth", "(Liz)")
    elizabeth = person("00001", "Elizabeth", legal_first_name: "Liz")

    described_class.new(dry_run: false).call

    expect(elizabeth.reload).to have_attributes(first_name: "Liz", legal_first_name: "Elizabeth")
  end

  it "fills only the other first name when the first name is already the nickname" do
    rolodex("00001", "Jennifer", "(Jenny)")
    rolodex("00002", "Ann", "(Ann)")
    jenny = person("00001", "Jenny")
    ann = person("00002", "Ann")

    service = described_class.new(dry_run: false).call

    expect(jenny.reload).to have_attributes(first_name: "Jenny", legal_first_name: "Jennifer")
    expect(outcome_for(service, ann)).to eq(:unchanged)
  end

  it "reports, without changing, a person whose first name changed since FileMaker" do
    rolodex("00001", "Kenneth", "(Ken)")
    sandra = person("00001", "Sandra")

    service = described_class.new(dry_run: false).call

    expect(outcome_for(service, sandra)).to eq(:skipped)
    expect(sandra.reload.first_name).to eq("Sandra")
  end

  it "follows the per-row exceptions" do
    rolodex("00001", "Van", "(Automatic)")
    rolodex("00002", "Malkia", "(Mack-eeyuh)")
    rolodex("00003", "Mickey", "(Marie Kahiau)")
    van = person("00001", "Van")
    malkia = person("00002", "Malkia")
    mickey = person("00003", "Mickey")

    described_class.new(dry_run: false, skip: [ "00001" ], pronunciation: [ "00002" ], other_name: [ "00003" ]).call

    expect(van.reload).to have_attributes(first_name: "Van", legal_first_name: nil)
    expect(malkia.reload).to have_attributes(first_name: "Malkia", pronunciation: "Mack-eeyuh")
    expect(mickey.reload).to have_attributes(first_name: "Mickey", legal_first_name: "Marie Kahiau")
  end

  it "changes a person reached by two rows with the same nickname once" do
    rolodex("00001", "Kailani", "(Kai)")
    rolodex("00002", "Kailani", "(Kai)")
    kailani = person("00001, 00002", "Kailani")

    service = described_class.new(dry_run: false).call

    expect(service.changes.count { |change| change.person.id == kailani.id }).to eq(1)
    expect(kailani.reload).to have_attributes(first_name: "Kai", legal_first_name: "Kailani")
  end

  it "reports a swap the person's validations reject" do
    rolodex("00001", "Patricia", "(Patty)")
    patricia = person("00001", "Patricia", email: "pat@example.com")
    create(:person, first_name: "Patty", last_name: "Lovelace", email: "pat@example.com", user: nil)

    service = described_class.new(dry_run: false).call

    expect(outcome_for(service, patricia)).to eq(:skipped)
    expect(patricia.reload.first_name).to eq("Patricia")
  end
end
