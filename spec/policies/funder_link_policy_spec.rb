require "rails_helper"

RSpec.describe FunderLinkPolicy do
  let(:link) { FunderLink.for(create(:organization)) }
  let(:admin) { create(:user, :admin) }

  def policy(user: nil, slug: nil, access_code: nil)
    described_class.new(link, user:, slug:, access_code:)
  end

  it "opens the page with the right slug" do
    expect(policy(slug: link.slug).apply(:show?)).to be(true)
    expect(policy(slug: "other").apply(:show?)).to be(false)
    expect(policy(user: admin).apply(:show?)).to be(true)
  end

  it "opens people's pages with the slug and code, or for admins" do
    expect(policy(slug: link.slug).apply(:read_people?)).to be(false)
    expect(policy(slug: link.slug, access_code: link.access_code).apply(:read_people?)).to be(true)
    expect(policy(slug: "other", access_code: link.access_code).apply(:read_people?)).to be(false)
    expect(policy(user: admin).apply(:read_people?)).to be(true)
  end

  it "opens people's pages for someone with an active job at the funder org" do
    person = create(:person)
    user = create(:user, person: person)
    expect(policy(user:, slug: link.slug).apply(:read_people?)).to be(false)

    create(:affiliation, person:, organization: link.funder)
    expect(policy(user:, slug: link.slug).apply(:read_people?)).to be(true)
  end

  it "opens people's pages for a person funder signed in as themselves" do
    person = create(:person)
    person_link = FunderLink.for(person)
    expect(described_class.new(person_link, user: create(:user, person:)).apply(:read_people?)).to be(true)
  end

  it "shows the link and code only to admins" do
    expect(policy(slug: link.slug).apply(:share?)).to be(false)
    expect(policy(user: admin).apply(:share?)).to be(true)
  end
end
