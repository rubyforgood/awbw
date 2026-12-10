require "rails_helper"

RSpec.describe IdenticalResubmission do
  let(:form) { create(:form) }
  let(:person) { create(:person) }

  describe ".digest" do
    it "ignores key order and surrounding whitespace" do
      expect(described_class.digest({ "1" => " Sam ", "2" => [ "a", "b" ] }))
        .to eq(described_class.digest({ "2" => [ "a", "b" ], "1" => "Sam" }))
    end

    it "changes when an answer changes" do
      expect(described_class.digest({ "1" => "Sam" })).not_to eq(described_class.digest({ "1" => "Sammy" }))
    end

    it "compares uploads by file name and size" do
      upload = -> { Rack::Test::UploadedFile.new(StringIO.new("hello"), "text/plain", original_filename: "note.txt") }

      expect(described_class.digest({ "1" => upload.call })).to eq(described_class.digest({ "1" => upload.call }))
    end
  end

  describe ".find" do
    let(:digest) { described_class.digest({ "1" => "Sam" }) }

    def submission_with(digest, **attrs)
      create(:form_submission, form: form, person: person, metadata: { described_class::DIGEST_KEY => digest }, **attrs)
    end

    it "finds the person's recent submission to the form with the same answers" do
      submission = submission_with(digest)

      expect(described_class.find(person: person, form: form, digest: digest)).to eq(submission)
    end

    it "skips a submission with different answers, another person's, or one past the window" do
      submission_with(described_class.digest({ "1" => "Sammy" }))
      create(:form_submission, form: form, person: create(:person), metadata: { described_class::DIGEST_KEY => digest })
      submission_with(digest, created_at: described_class::WINDOW.ago - 1.minute)

      expect(described_class.find(person: person, form: form, digest: digest)).to be_nil
    end

    it "skips a match that a later submission with different answers replaced" do
      submission_with(digest, created_at: 2.minutes.ago)
      submission_with(described_class.digest({ "1" => "Sammy" }), created_at: 1.minute.ago)

      expect(described_class.find(person: person, form: form, digest: digest)).to be_nil
    end

    it "never matches without a person" do
      create(:form_submission, form: form, person: nil, metadata: { described_class::DIGEST_KEY => digest })

      expect(described_class.find(person: nil, form: form, digest: digest)).to be_nil
    end
  end
end
