require "rails_helper"

RSpec.describe "Date filters with a typo year" do
  let(:typo) { "20205-06-01" }

  it "ignores the typo instead of crashing each filter's query" do
    expect { Payment.search_by_params(start_date: typo, end_date: typo).to_a }.not_to raise_error
    expect { FormSubmission.search_by_params(start_date: typo, end_date: typo).to_a }.not_to raise_error
    expect { ContinuingEducationRegistration.search_by_params(issued_from: typo, issued_to: typo).to_a }.not_to raise_error
    expect { Comment.created_on_or_after(typo).created_on_or_before(typo).to_a }.not_to raise_error
    expect { Notification.created_on_or_after(typo).created_on_or_before(typo).to_a }.not_to raise_error
    expect { EventRegistration.registered_between(typo, typo).to_a }.not_to raise_error
  end
end
