require "rails_helper"

RSpec.describe SnapshotReturnPath do
  describe ".local_path" do
    it "keeps the path and query of a page on this site" do
      expect(described_class.local_path("http://www.example.com/organizations?query=harbor&page=2", host: "www.example.com")).to eq("/organizations?page=2&query=harbor")
      expect(described_class.local_path("/organizations/5/edit")).to eq("/organizations/5/edit")
    end

    it "drops the reopen marker so it isn't added twice" do
      expect(described_class.local_path("/organizations?organization_snapshot=5&page=2")).to eq("/organizations?page=2")
    end

    it "refuses anything that could leave the site" do
      [ nil, "", "//evil.example/x", "evil.example/x", "http://evil.example/x", "javascript:alert(1)", "http://[bad" ].each do |url|
        expect(described_class.local_path(url)).to be_nil, url.inspect
      end
    end
  end

  describe ".reopening" do
    let(:organization) { build_stubbed(:organization, id: 7) }

    it "adds the marker to a path with or without a query" do
      expect(described_class.reopening("/organizations", organization)).to eq("/organizations?organization_snapshot=7")
      expect(described_class.reopening("/organizations?page=2", organization)).to eq("/organizations?page=2&organization_snapshot=7")
    end
  end
end
