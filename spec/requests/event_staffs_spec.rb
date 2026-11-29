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

      expect_frame_breakout(response.body, edit_event_staff_path(event_staff))
      expect_frame_breakout(response.body, staff_event_path(event, return_to: "event_staffs"))
      expect(response.body).not_to include(edit_person_path(person))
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

    %w[person event title expected_to_attend created_at].each do |sort|
      it "sorts by #{sort}" do
        get event_staffs_path(sort: sort, direction: "asc"), headers: { "Turbo-Frame" => "event_staffs_results" }

        expect(response).to have_http_status(:ok)
      end
    end

    it "sorts attending staff first when descending" do
      create(:event_staff, title: "Greeter", expected_to_attend: false)
      event_staff.update!(expected_to_attend: true)

      get event_staffs_path(sort: "expected_to_attend", direction: "desc"), headers: { "Turbo-Frame" => "event_staffs_results" }

      expect(response.body.index("Lead facilitator")).to be < response.body.index("Greeter")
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

    it "returns from the event's staff page to the index" do
      get staff_event_path(event, return_to: "event_staffs")

      expect(response.body).to include("← Event staff", event_staffs_path)
    end

    it "returns from the event's staff page to the staff record" do
      get staff_event_path(event, return_to: "event_staff", event_staff_id: event_staff.id)

      expect(response.body).to include("← Edit event staff", edit_event_staff_path(event_staff))
    end

    it "renders the edit page" do
      get edit_event_staff_path(event_staff)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Quillon", "Spring facilitator training", "Lead facilitator")
    end

    it "shows the person's profile bio read-only with a pointer to their profile" do
      person.update!(bio: "Paints with community groups.", profile_show_bio: true)

      get edit_event_staff_path(event_staff)

      expect(response.body).to include("Paints with community groups.", "Lives on their profile and shows on every event", edit_person_path(person))
    end

    it "updates role, attendance, and bio but not the event or person" do
      other_event = create(:event)

      patch event_staff_path(event_staff), params: {
        event_staff: { title: "Co-facilitator", expected_to_attend: "1", bio: "Event bio", event_id: other_event.id }
      }

      expect(response).to redirect_to(event_staffs_path)
      expect(event_staff.reload).to have_attributes(title: "Co-facilitator", expected_to_attend: true, bio: "Event bio", event: event)
    end

    it "re-renders edit when invalid" do
      patch event_staff_path(event_staff), params: { event_staff: { title: "x" * 256 } }

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("Event role is too long")
    end

    it "removes the staff record" do
      expect { delete event_staff_path(event_staff) }.to change(EventStaff, :count).by(-1)
      expect(response).to redirect_to(event_staffs_path)
    end
  end

  describe "as a non-admin" do
    before { sign_in create(:user) }

    it "denies the index" do
      get event_staffs_path
      expect(response).to redirect_to(root_path)
    end

    it "denies edit" do
      get edit_event_staff_path(event_staff)
      expect(response).to redirect_to(root_path)
    end

    it "denies destroy" do
      expect { delete event_staff_path(event_staff) }.not_to change(EventStaff, :count)
    end

    it "denies create" do
      expect {
        post event_staffs_path, params: { event_staff: { event_id: event.id, person_id: create(:person).id } }
      }.not_to change(EventStaff, :count)
    end
  end
end
