require "rails_helper"

RSpec.describe "Public form double-submit", type: :system do
  let(:form) { create(:form, name: "Collaboration agreement", slug: "collaboration-agreement", published: true) }

  before do
    create(:form_field, form: form, name: "First name", field_identifier: "first_name", required: true)
    create(:form_field, form: form, name: "Last name", field_identifier: "last_name", required: true)
    create(:form_field, form: form, name: "Email", field_identifier: "primary_email", required: true)
  end

  it "records one submission when Submit is double-clicked" do
    visit public_form_path(form.slug)
    page.execute_script("window.stayedOnPage = true")
    fill_in "First name", with: "Sam"
    fill_in "Last name", with: "Rivera"
    fill_in "Email", with: "sam@example.com"

    page.execute_script(<<~JS)
      const button = document.querySelector('form button[type="submit"], form input[type="submit"]')
      document.addEventListener("turbo:submit-start", () => { window.submittingLabel = button.textContent.trim() }, { once: true })
      button.click()
      setTimeout(() => button.click(), 50)
    JS

    expect(page).to have_content("your response has been submitted")
    expect(page.evaluate_script("window.stayedOnPage")).to be(true)
    expect(page.evaluate_script("window.submittingLabel")).to eq("Submitting…")
    expect(FormSubmission.where(form: form).count).to eq(1)
  end
end
