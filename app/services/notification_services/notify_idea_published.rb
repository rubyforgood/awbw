module NotificationServices
  # Records written in-house send nothing; only one that came from an idea has a submitter waiting to hear.
  class NotifyIdeaPublished
    def self.call(record:, idea:, kind:)
      new(record:, idea:, kind:).call
    end

    def initialize(record:, idea:, kind:)
      @record = record
      @idea = idea
      @kind = kind
    end

    def call
      return unless @idea
      return if @record.notifications.exists?(kind: [ @kind, fyi_kind ])

      NotifyAuthors.call(record: @record, kind: @kind)
      CreateNotification.call(
        noticeable: @record,
        kind: fyi_kind,
        recipient_role: :admin,
        recipient_email: Setting.programs_email,
        notification_type: 0)
    end

    private

    def fyi_kind = :"#{@kind}_fyi"
  end
end
