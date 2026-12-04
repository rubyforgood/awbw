require 'rails_helper'

RSpec.describe ContactUsMailer do
  describe '#hello' do
    it 'sends to the program email' do
      contact_params = {
        subject: 'Test Subject',
        from: 'test@example.com',
        q: 'general',
        first_name: 'John',
        last_name: 'Doe',
        organization: 'Test Agency',
        message: 'This is a test message'
      }

      mail = described_class.hello(contact_params)

      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
      expect(mail.subject).to eq('AWBW Portal: [FYI] New contact form submission from John Doe: Test Subject')
      expect(mail.from).to eq([ 'test@example.com' ])
    end

    it 'works when q is nil' do
      contact_params = {
        subject: 'Test Subject',
        from: 'test@example.com',
        q: nil,
        first_name: 'John',
        last_name: 'Doe',
        organization: 'Test Agency',
        message: 'This is a test message'
      }

      mail = described_class.hello(contact_params)

      expect(mail.to).to eq([ EmailConfigHelpers::PROGRAMS_EMAIL ])
    end

    it 'renders the email content correctly for non-logged in user' do
      contact_params = {
        subject: 'Test Subject',
        from: 'test@example.com',
        q: 'general',
        first_name: 'John',
        last_name: 'Doe',
        organization: 'Test Agency',
        message: 'This is a test message'
      }

      mail = described_class.hello(contact_params)

      expect(mail.body.encoded).to include('John Doe')
      expect(mail.body.encoded).to include('This is a test message')
      expect(mail.body.encoded).to include('Test Agency')
    end

    it 'renders the email content correctly for logged in user' do
      user = create(:user, :with_person)
      contact_params = {
        subject: 'Test Subject',
        from: user.email,
        q: 'general',
        first_name: user.person.first_name,
        last_name: user.person.last_name,
        organization: 'Test Agency',
        message: 'This is a test message from logged in user'
      }

      mail = described_class.hello(contact_params, user)

      expect(mail.body.encoded).to include("#{user.person.first_name} #{user.person.last_name}")
      expect(mail.body.encoded).to include('This is a test message from logged in user')
    end
  end

  describe "plain-text parts" do
    let(:contact_params) do
      { subject: "Test Subject", from: "test@example.com", first_name: "John", last_name: "Doe", organization: "Test Agency", message: "Hello there" }
    end

    it "sends the confirmation with a plain-text part" do
      text = described_class.confirmation(contact_params).text_part.body.decoded

      expect(text).to include("Hello John,", "Subject: Test Subject", "Hello there")
      expect(text).not_to include("<")
    end

    it "sends the FYI with a plain-text part" do
      text = described_class.hello(contact_params).text_part.body.decoded

      expect(text).to include("John Doe has submitted", "Organization: Test Agency", "Hello there")
      expect(text).not_to include("<")
    end
  end
end
