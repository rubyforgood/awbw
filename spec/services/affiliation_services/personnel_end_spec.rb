require "rails_helper"

RSpec.describe AffiliationServices::PersonnelEnd do
  subject(:ends) { described_class.new }

  def row(notes, entered: "2013-01-04 00:00:00", saved: "2023-02-14 00:00:00")
    FmPersonnel.create!(fm_id: "PS1", data: { "PersonID" => "001", "ProjectID" => "P1", "DateEntered" => entered,
                                              "DateTimeModified" => saved, "Status" => "Inactive", "Notes" => notes })
  end

  it "reads a two-digit year in a note as this century" do
    notes = "8/11/17: No longer active program. 1/24/2013: No longer at agency. 1/4/2013: Now women's leader."

    expect(ends.for(row(notes))).to eq([ Date.new(2017, 8, 11), :notes ])
  end

  it "reads a two-digit year later than this one as last century" do
    expect(ends.for(row("8/11/98: No longer at agency.", entered: "1997-01-04 00:00:00"))).to eq([ Date.new(1998, 8, 11), :notes ])
  end

  it "reads deactivated as stopping" do
    notes = "3/15/2024: Deactivated in all places per email. 11/3/2022: Set up as AF in all places."

    expect(ends.for(row(notes, entered: "2022-11-03 00:00:00"))).to eq([ Date.new(2024, 3, 15), :notes ])
  end

  it "passes over notes about a training login or the liaison role" do
    notes = "1/4/2013: Set up as AF, removed as user in TalentLMS. 5/6/2014: No longer the program liaison."

    expect(ends.for(row(notes))).to eq([ Date.new(2023, 2, 14), :saved ])
  end
end
