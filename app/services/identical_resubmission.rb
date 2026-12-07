# Spots a form sent again with the same answers moments later (a Back-button resubmit
# or a retry), so submit services return the saved submission instead of recording it
# twice. Anonymous submissions have no person to match, so they always record.
class IdenticalResubmission
  WINDOW = 10.minutes
  DIGEST_KEY = "answers_digest".freeze

  def self.digest(*answers)
    Digest::SHA256.hexdigest(JSON.generate(normalize(answers)))
  end

  def self.find(person:, form:, digest:)
    return unless person

    FormSubmission.where(person:, form:, created_at: WINDOW.ago..)
      .order(created_at: :desc)
      .find { |submission| submission.metadata&.[](DIGEST_KEY) == digest }
  end

  # An upload compares by name and size: a resubmit sends the same file again.
  def self.normalize(value)
    case value
    when Hash then value.to_h { |key, nested| [ key.to_s, normalize(nested) ] }.sort.to_h
    when Array then value.map { |nested| normalize(nested) }
    when String then value.strip
    else
      value.respond_to?(:original_filename) ? [ value.original_filename, value.size ] : value
    end
  end
  private_class_method :normalize
end
