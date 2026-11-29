require "rails_helper"

RSpec.describe "EventStaffs", type: :request do
  let(:admin) { create(:user, :admin) }
  let(:event) { create(:event, title: "Spring facilitator training") }
  let(:person) { create(:person, first_name: "Quillon", last_name: "Brasswick") }
  let!(:event_staff) { create(:event_staff, event: event, person: person, title: "Lead facilitator") }

  describe "as an admin" do
    before { sign_in admin }

    it "renders the index shell without loading rows" do
      get event_staffs_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("event_staffs_results")
      expect(response.body).not_to include("Quillon")
    end

    it "lists staff in the results frame" do
      get event_staffs_path, headers: { "Turbo-Frame" => "event_staffs_results" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("event_staffs_results")
      expect(response.body).to include("Quillon", "Spring facilitator training", "Lead facilitator")
    end

    it "breaks row links out of the results frame" do
      get event_staffs_path, headers: { "Turbo-Frame" => "event_staffs_results" }

      expect_frame_breakout(response.body, edit_person_path(person))
      expect_frame_breakout(response.body, edit_staff_event_path(event, return_to: "event_staffs"))
    end

    it "filters by event" do
      create(:event_staff, event: create(:event, title: "Other gathering"))

      get event_staffs_path(event_id: event.id), headers: { "Turbo-Frame" => "event_staffs_results" }

      expect(response.body).to include("Spring facilitator training")
      expect(response.body).not_to include("Other gathering")
    end

    it "filters by title and attendance" do
      create(:event_staff, title: "Greeter", expected_to_attend: true)

      get event_staffs_path(title: "greet", expected_to_attend: "yes"), headers: { "Turbo-Frame" => "event_staffs_results" }

      expect(response.body).to include("Greeter")
      expect(response.body).not_to include("Lead facilitator")
    end

    %w[person event title created_at].each do |sort|
      it "sorts by #{sort}" do
        get event_staffs_path(sort: sort, direction: "asc"), headers: { "Turbo-Frame" => "event_staffs_results" }

        expect(response).to have_http_status(:ok)
      end
    end

    it "prefills the event on new" do
      get new_event_staff_path(event_id: event.id)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Spring facilitator training")
    end

    it "creates staff and returns to the index" do
      other = create(:person)

      expect {
        post event_staffs_path, params: { event_staff: { event_id: event.id, person_id: other.id, title: "Greeter", expected_to_attend: "1" } }
      }.to change(EventStaff, :count).by(1)

      expect(response).to redirect_to(event_staffs_path)
      expect(EventStaff.last).to have_attributes(event: event, person: other, title: "Greeter", expected_to_attend: true)
    end

    it "re-renders new when the person is already on the event" do
      expect {
        post event_staffs_path, params: { event_staff: { event_id: event.id, person_id: person.id, title: "Staff" } }
      }.not_to change(EventStaff, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("is already staff on this event")
    end

    it "returns to the index after saving the event's staff editor" do
      patch staff_event_path(event, return_to: "event_staffs"),
        params: { event: { event_staffs_attributes: { "0" => { id: event_staff.id, title: "Co-facilitator" } } } }

      expect(response).to redirect_to(event_staffs_path)
    end
  end

  describe "as a non-admin" do
    before { sign_in create(:user) }

    it "denies the index" do
      get event_staffs_path
      expect(response).to redirect_to(root_path)
    end

    it "denies create" do
      expect {
        post event_staffs_path, params: { event_staff: { event_id: event.id, person_id: create(:person).id } }
      }.not_to change(EventStaff, :count)
    end
  end
end
