require "rails_helper"

RSpec.describe FilemakerCoded do
  describe ".with_filemaker_code" do
    it "matches a code anywhere in the list, however it's spaced" do
      single = create(:person, filemaker_code: "00006")
      listed = create(:person, filemaker_code: "00012,00006")
      spaced = create(:person, filemaker_code: "00012 , 00006")
      create(:person, filemaker_code: "000066")
      create(:person, filemaker_code: nil)

      expect(Person.with_filemaker_code(" 00006 ")).to contain_exactly(single, listed, spaced)
    end

    it "ignores tabs, line breaks, and non-breaking spaces stored in the list" do
      messy = create(:person)
      messy.update_columns(filemaker_code: "00012,\t00006\u00A0\n")

      expect(Person.with_filemaker_code("00006")).to contain_exactly(messy)
    end
  end

  describe ".with_any_filemaker_code" do
    it "matches records carrying any of the codes" do
      first = create(:person, filemaker_code: "00006")
      second = create(:person, filemaker_code: "00012, 00099")
      create(:person, filemaker_code: "00013")

      expect(Person.with_any_filemaker_code(%w[00006 00012])).to contain_exactly(first, second)
    end

    it "matches nothing for no codes" do
      create(:person, filemaker_code: "00006")

      expect(Person.with_any_filemaker_code([])).to be_empty
    end
  end

  describe ".with_code_in_archive" do
    before do
      FmRolodex.create!(fm_id: "00006", data: {})
      FmRolodex.create!(fm_id: "PS00012", data: {})
    end

    it "matches records with any code that names an archive row, however it's spaced" do
      single = create(:person, filemaker_code: "00006")
      listed = create(:person, filemaker_code: "00099, PS00012")
      messy = create(:person)
      messy.update_columns(filemaker_code: "00099,\t00006\u00A0\n")
      create(:person, filemaker_code: "000066")
      create(:person, filemaker_code: "00099")
      create(:person, filemaker_code: nil)

      expect(Person.with_code_in_archive(FmRolodex)).to contain_exactly(single, listed, messy)
    end

    it "chains onto other scopes" do
      kept = create(:person, first_name: "Kept", filemaker_code: "00006")
      create(:person, first_name: "Other", filemaker_code: "00006")

      expect(Person.where(first_name: "Kept").with_code_in_archive(FmRolodex)).to contain_exactly(kept)
    end
  end

  describe ".code_shaped?" do
    it "accepts what a FileMaker code looks like" do
      expect(described_class.code_shaped?("36354")).to be(true)
      expect(described_class.code_shaped?(" ORG00001 ")).to be(true)
    end

    it "rejects names, emails, and multi-word text" do
      expect(described_class.code_shaped?("Harbor House")).to be(false)
      expect(described_class.code_shaped?("pat2@example.com")).to be(false)
      expect(described_class.code_shaped?("Unit 4")).to be(false)
    end
  end

  describe "#filemaker_codes" do
    it "splits on commas only, dropping every kind of whitespace" do
      person = build(:person)
      person.filemaker_code = " 00006\t,\n00012\u00A0, ,00006"

      expect(person.filemaker_codes).to eq(%w[00006 00012])
    end

    it "keeps a list joined by another separator as one code" do
      expect(build(:person, filemaker_code: "00006; 00012").filemaker_codes).to eq([ "00006;00012" ])
    end
  end

  describe "saving" do
    it "stores the codes as a sorted, comma-space list" do
      person = create(:person, filemaker_code: "00012 ,\t00006,00012\n")

      expect(person.reload.filemaker_code).to eq("00006, 00012")
    end

    it "stores nil for a blank list" do
      expect(create(:person, filemaker_code: " , \t").reload.filemaker_code).to be_nil
    end

    it "holds a list longer than a varchar(255), as merges and imports keep adding codes" do
      codes = (1..100).map { |n| format("%05d", n) }
      person = create(:person, filemaker_code: codes.join(","))

      expect(person.reload.filemaker_codes).to eq(codes)
    end
  end

  describe ".filemaker_archives" do
    it "names the archive tables each coded model points into" do
      expect(Person.filemaker_archives).to eq([ FmRolodex ])
      expect(Organization.filemaker_archives).to eq([ FmProject, FmOrganization, FmRolodex ])
      expect(Affiliation.filemaker_archives).to eq([ FmProject, FmPersonnel, FmPeopleToOrganization ])
    end
  end
end
