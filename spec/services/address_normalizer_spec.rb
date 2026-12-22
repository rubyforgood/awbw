# frozen_string_literal: true

require "rails_helper"

RSpec.describe AddressNormalizer do
  describe ".street" do
    it "matches suffix, directional, and unit spellings" do
      expect(described_class.street("123 North Main Street, Suite 4"))
        .to eq(described_class.street("123 N. Main St #4"))
    end

    it "treats apartment, unit, and # as one designator" do
      expect(described_class.street("9 Elm Rd Apt. 2")).to eq(described_class.street("9 Elm Road Unit 2"))
      expect(described_class.street("9 Elm Rd Apt #2")).to eq(described_class.street("9 Elm Rd #2"))
    end

    it "spells ordinal streets as numbers" do
      expect(described_class.street("400 First Avenue")).to eq(described_class.street("400 1st Ave"))
    end

    it "matches a numbered street with or without its ordinal suffix" do
      expect(described_class.street("100 27 st west")).to eq(described_class.street("100 27th St W"))
      expect(described_class.street("100 27th St W")).not_to eq(described_class.street("100 28th St W"))
    end

    it "matches post office box spellings" do
      expect(described_class.street("Post Office Box 12")).to eq(described_class.street("P.O. Box 12"))
    end

    it "matches post office box spellings with odd spacing" do
      [ "P O Box 998", "P. O. Box 998", "POBox 998", "PO Box998" ].each do |spelling|
        expect(described_class.street(spelling)).to eq(described_class.street("PO Box 998")), spelling
      end
    end

    it "matches a number and letters written with or without a space between them" do
      expect(described_class.street("1521B Leigh Way")).to eq(described_class.street("1521 B Leigh Way"))
      expect(described_class.street("543N Fairfax Ave #108")).to eq(described_class.street("543 N Fairfax Ave #108"))
      expect(described_class.street("1201 W 5th St Ste T700")).to eq(described_class.street("1201 W 5th St Ste T-700"))
      expect(described_class.street("8721 Sunset Blvd PH7")).to eq(described_class.street("8721 Sunset Blvd PH 7"))
    end

    it "keeps an ordinal street whole when splitting numbers from letters" do
      expect(described_class.street("100 27th St")).to eq("100 27 st")
      expect(described_class.street("100 27th St")).not_to eq(described_class.street("100 28th St"))
    end

    it "keeps different house numbers apart" do
      expect(described_class.street("1 Main St")).not_to eq(described_class.street("2 Main St"))
    end
  end

  it "matches saint, mount, and fort city spellings" do
    expect(described_class.city("Saint Louis")).to eq(described_class.city("St. Louis"))
    expect(described_class.city("Mount Shasta")).to eq(described_class.city("Mt Shasta"))
    expect(described_class.city("Fort Worth")).to eq(described_class.city("Ft. Worth"))
  end

  it "maps state names to their abbreviation" do
    expect(described_class.state("California")).to eq("ca")
    expect(described_class.state("C.A.")).to eq("ca")
    expect(described_class.state("New York")).to eq("ny")
    expect(described_class.state("Ontario")).to eq("ontario")
  end

  it "compares a ZIP+4 on its first five digits and ignores postal-code spacing" do
    expect(described_class.zip("90001-1234")).to eq("90001")
    expect(described_class.zip(" 90001 ")).to eq("90001")
    expect(described_class.zip("K1A 0B1")).to eq(described_class.zip("k1a0b1"))
  end

  it "reads US spellings, and a blank country in a US state, as the US" do
    expect([ "USA", "U.S.", "United States of America" ].map { |value| described_class.country(value) }.uniq).to eq([ "us" ])
    expect(described_class.country(nil, in_state: "California")).to eq("us")
    expect(described_class.country(nil, in_state: "Ontario")).to eq("")
    expect(described_class.country("Canada")).to eq("canada")
  end

  it "reads spaced initials and a leading \"the\" in a US country name as the US" do
    [ "U. S. A.", "U. S.", "U.S. of America", "the United States" ].each do |value|
      expect(described_class.country(value)).to eq("us"), value
    end
    expect(described_class.country("United Kingdom")).to eq(described_class.country("united  kingdom."))
  end

  it "drops a trailing county" do
    expect(described_class.county("Los Angeles County")).to eq(described_class.county("los angeles"))
  end

  it "treats an unknown type or locality as blank" do
    expect(described_class.known_text("Unknown")).to eq("")
    expect(described_class.known_text("LA City")).to eq("la city")
  end

  describe ".street_parts" do
    it "splits the direction and unit off the street" do
      expect(described_class.street_parts("1000 N. Alameda St, Suite 240")).to eq([ "1000 alameda st", "n", "# 240" ])
      expect(described_class.street_parts("100 27th St West")).to eq([ "100 27 st", "w", "" ])
    end

    it "reads a building, floor, or room as part of the unit" do
      expect(described_class.street_parts("9645 Arrow Rte., Bldg 5, Ste. A")).to eq([ "9645 arrow rte", "", "bldg 5 # a" ])
    end

    it "leaves a street with no number whole" do
      expect(described_class.street_parts("PO Box 12")).to eq([ "po box 12", "", "" ])
    end
  end

  describe ".signature" do
    it "matches the same place written two ways" do
      written = build(:address, street_address: "123 North Main Street", city: "Saint Louis", state: "Missouri",
                                zip_code: "63101-1234", country: nil, county: "St. Louis County", district: nil,
                                address_type: nil, locality: "Unknown")
      abbreviated = build(:address, street_address: "123 N Main St.", city: "St. Louis", state: "MO",
                                    zip_code: "63101", country: "USA", county: "St Louis", district: "",
                                    address_type: "unknown", locality: nil)

      expect(described_class.signature(written)).to eq(described_class.signature(abbreviated))
    end
  end
end
