require "rails_helper"

RSpec.describe OrganizationHelper, type: :helper do
  describe "#organization_profile_button" do
    let(:organization) { create(:organization, name: "Harbor House") }
    let(:may_open_snapshot) { false }

    before { allow(helper).to receive(:allowed_to?).with(:snapshot?, organization).and_return(may_open_snapshot) }

    it "leaves the snapshot trigger off for a viewer who may not open it" do
      expect(helper.organization_profile_button(organization)).not_to include(organization_snapshot_path(organization))
    end

    context "when the viewer may open a snapshot" do
      let(:may_open_snapshot) { true }

      it "renders the snapshot trigger as a sibling of the profile link" do
        html = Nokogiri::HTML(helper.organization_profile_button(organization))
        snapshot_link = html.at_css("a[href='#{organization_snapshot_path(organization)}']")

        expect(snapshot_link["data-turbo-stream"]).to eq("true")
        expect(snapshot_link["aria-label"]).to eq("Snapshot for Harbor House")
        expect(html.at_css("a[href='#{organization_path(organization)}']").css("a")).to be_empty
      end
    end

    it "forwards a caller's data-turbo-frame onto the link so call sites can break out of a frame" do
      link = Nokogiri::HTML(
        helper.organization_profile_button(organization, data: { turbo_frame: "_top" })
      ).at_css("a")
      expect(link["data-turbo-frame"]).to eq("_top")
    end
  end
end
