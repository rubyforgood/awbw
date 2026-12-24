require "rails_helper"

# Every name search widens to change requests only when its caller passes with_requests.
RSpec.describe "Name searches that include change requests" do
  let(:person) { create(:person_without_user, first_name: "Marisol", last_name: "Oldname") }
  let(:other) { create(:person_without_user, first_name: "Bob", last_name: "Builder") }

  before do
    create(:profile_change_request, :other, person: person, details: "My last name is now Quillfeather.")
    create(:profile_change_request, :primary_email, person: person, requested_value: "fresh@newmail.org")
  end

  shared_examples "a name search" do
    it "matches a requested name or email, alone or with a name on file, only when asked" do
      [ "Quillfeather", "fresh@newmail", "Marisol Quillfeather" ].each do |query|
        expect(search.call(query, true).ids).to eq([ record.id ]), query
        expect(search.call(query, false)).to be_empty, query
      end
      expect(search.call("Marisol", false).ids).to eq([ record.id ])
      expect(search.call("Bob Quillfeather", true)).to be_empty
    end
  end

  describe "EventRegistration.keyword" do
    let!(:record) { create(:event_registration, registrant: person) }
    let(:search) { ->(query, with_requests) { EventRegistration.where(id: [ record, create(:event_registration, registrant: other) ]).keyword(query, with_requests:) } }

    it_behaves_like "a name search"
  end

  describe "EventRegistration.search_by_params registrant name" do
    let!(:record) { create(:event_registration, registrant: person) }
    let(:search) { ->(query, with_requests) { EventRegistration.search_by_params({ registrant_name: query }, with_requests:) } }

    it_behaves_like "a name search"
  end

  describe "Payment.search_by_params person name" do
    let!(:record) { create(:payment, person: person) }
    let(:search) { ->(query, with_requests) { Payment.search_by_params({ person_name: query }, with_requests:) } }

    before { create(:payment, person: other) }

    it_behaves_like "a name search"
  end

  describe "MembershipInvoice.by_person_name" do
    let!(:record) { create(:membership_invoice, membership: create(:membership, person: person)) }
    let(:search) { ->(query, with_requests) { MembershipInvoice.by_person_name(query, with_requests:) } }

    before { create(:membership_invoice, membership: create(:membership, person: other)) }

    it_behaves_like "a name search"
  end

  describe "MembershipDirectory" do
    let!(:record) { create(:membership, person: person) }
    let(:search) { ->(query, with_requests) { MembershipDirectory.new({ person_name: query }, with_requests:).scope } }

    before { create(:membership, person: other) }

    it_behaves_like "a name search"
  end

  describe "User.activity_search" do
    let!(:record) { create(:user, person: person) }
    let(:search) { ->(query, with_requests) { User.activity_search(query, with_requests:) } }

    before { create(:user, person: other) }

    it_behaves_like "a name search"
  end
end
