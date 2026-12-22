require "rails_helper"

RSpec.describe SnapshotReturnPath do
  describe ".local_path" do
    it "keeps the path and query of a page on this site" do
      expect(described_class.local_path("http://www.example.com/organizations?query=harbor&page=2", host: "www.example.com")).to eq("/organizations?page=2&query=harbor")
      expect(described_class.local_path("/organizations/5/edit")).to eq("/organizations/5/edit")
    end

    it "drops an earlier highlight so it isn't added twice" do
      expect(described_class.local_path("/organizations?highlight_organization=5&page=2")).to eq("/organizations?page=2")
    end

    it "refuses anything that could leave the site" do
      [ nil, "", "//evil.example/x", "evil.example/x", "http://evil.example/x", "javascript:alert(1)", "http://[bad" ].each do |url|
        expect(described_class.local_path(url)).to be_nil, url.inspect
      end
    end
  end

  describe ".highlighting" do
    it "adds the highlight and anchor to a path with or without a query" do
      expect(described_class.highlighting("/organizations", 7, anchor: "row-7")).to eq("/organizations?highlight_organization=7#row-7")
      expect(described_class.highlighting("/organizations?page=2", 7, anchor: "row-7")).to eq("/organizations?page=2&highlight_organization=7#row-7")
    end
  end
end
