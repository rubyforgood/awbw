# frozen_string_literal: true

module UserServices
  # Folds one login into another: everything the deleted login owns or stamped moves
  # to the kept login, then the deleted login is destroyed. Shared by the logins
  # deduper and the people deduper (which folds a merged person's extra logins so
  # the kept person ends with one).
  class MergeLogins
    # Audit stamps and analytics carry no DB foreign key to users, so name them for the merge to move.
    REFERENCE_COLUMNS = %w[user_id created_by_id updated_by_id welcome_instructions_sent_by_id].freeze

    def self.deduper(logger: Rails.logger, dry_run: false)
      ModelDeduper.new(model_class: User, logger: logger, dry_run: dry_run, reference_columns: REFERENCE_COLUMNS)
    end

    # paper_trail records the acting login as a string id, outside the foreign-key scan.
    def self.reassign_whodunnit(from_id, to_id)
      PaperTrail::Version.where(whodunnit: from_id.to_s).update_all(whodunnit: to_id.to_s)
    end

    # Devise's pending email change; the token rides along so the link already emailed confirms the keeper.
    PENDING_EMAIL_COLUMNS = %w[unconfirmed_email confirmation_token confirmation_sent_at].freeze

    # A confirmed keeper with no pending change of its own can take the deleted login's.
    def self.takes_pending_email?(keep, delete)
      return false if delete.unconfirmed_email.blank? || keep.unconfirmed_email.present? || !keep.confirmed?

      !delete.unconfirmed_email.casecmp?(keep.email)
    end

    # Assigned only: save the keeper after the merge destroys the deleted login, whose token is unique.
    def self.carry_pending_email(keep, delete)
      keep.assign_attributes(delete.slice(*PENDING_EMAIL_COLUMNS)) if takes_pending_email?(keep, delete)
    end

    def initialize(keep, delete, logger: Rails.logger)
      @keep = keep
      @delete = delete
      @logger = logger
    end

    def call
      ActiveRecord::Base.transaction do
        self.class.carry_pending_email(@keep, @delete)
        self.class.deduper(logger: @logger).merge(@keep, @delete)
        self.class.reassign_whodunnit(@delete.id, @keep.id)
        @keep.save! if @keep.changed?
      end
    end
  end
end
