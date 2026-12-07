module AffiliationServices
  # A returning facilitator's reinstatement agreement (ADR-0002) renews their standing
  # at the organization from the day they submitted it:
  #
  # - Facilitator: any open facilitator affiliation there ends the day before (D4) and a
  #   new one starts that day — every reinstatement leaves its own row, beside the
  #   history it follows.
  # - Job: the job they hold is kept when the title is unchanged (or the form gives
  #   none); an untitled one takes the new title; otherwise the open jobs end the day
  #   before and the new title starts. With no job there, a form that names the org
  #   still starts an untitled one (`untitled_job:`).
  #
  # A facilitator row already starting on or after that day is this reinstatement's
  # own, so a second run (arrival, then an admin's link) changes nothing. Ended and started rows
  # get a system comment. Returns the address changes PointAtAddress reports.
  class Reinstate
    COMMENT_TOPIC = "Reinstatement".freeze

    def self.call(person:, organization:, reinstated_on:, job_title: nil, organization_address: nil, repoint_address: true,
                  untitled_job: false)
      new(person:, organization:, reinstated_on:, job_title:, organization_address:, repoint_address:, untitled_job:).call
    end

    def initialize(person:, organization:, reinstated_on:, job_title: nil, organization_address: nil, repoint_address: true,
                   untitled_job: false)
      @person = person
      @organization = organization
      @reinstated_on = reinstated_on.to_date
      @job_title = job_title.presence&.strip
      @job_title = nil if @job_title == Affiliation::FACILITATOR_LABEL
      @organization_address = organization_address
      @repoint_address = repoint_address
      @untitled_job = untitled_job
    end

    def call
      ActiveRecord::Base.transaction do
        renew_facilitator
        renew_job
        PointAtAddress.call(person: @person, organization: @organization, address: @organization_address,
                            repoint: @repoint_address)
      end
    end

    private

    def renew_facilitator
      rows = open_rows.facilitators
      return if rows.any? { |row| started_by_now?(row) }

      rows.each { |row| end_row(row) }
      start_row(Affiliation::TYPE_FACILITATOR, nil)
    end

    def renew_job
      jobs = open_rows.jobs.to_a
      return start_untitled_job(jobs) unless @job_title
      return if jobs.any? { |row| row.title&.casecmp?(@job_title) }

      untitled = jobs.find { |row| row.title.nil? }
      return untitled.update!(title: @job_title) if untitled

      jobs.each { |row| end_row(row) }
      start_row(Affiliation::TYPE_JOB, @job_title, start_date: nil)
    end

    def start_untitled_job(jobs)
      return if jobs.any? || !@untitled_job

      start_row(Affiliation::TYPE_JOB, nil, start_date: nil)
    end

    # Rows still open on the reinstatement day, judged by dates rather than today.
    def open_rows
      @person.affiliations.where(organization: @organization, inactive: false)
        .where("affiliations.end_date IS NULL OR affiliations.end_date >= ?", @reinstated_on)
    end

    def started_by_now?(row)
      row.start_date.present? && row.start_date >= @reinstated_on
    end

    def end_row(row)
      row.update!(end_date: @reinstated_on - 1.day)
      note(row, "Ended #{format_date(row.end_date)}: reinstated #{format_date(@reinstated_on)}.")
    end

    def start_row(type, title, start_date: @reinstated_on)
      row = @person.affiliations.create!(organization: @organization, type: type, title: title, start_date: start_date,
                                         organization_address: @organization_address)
      note(row, "Started by the reinstatement submitted #{format_date(@reinstated_on)}.") if type == Affiliation::TYPE_FACILITATOR
    end

    def note(row, body)
      row.comments.create_as_system!(topic: COMMENT_TOPIC, body: body)
    end

    def format_date(date) = date.strftime("%b %-d, %Y")
  end
end
