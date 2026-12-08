class BulkInviteService
  attr_reader :ids, :dry_run, :sender, :results

  # sender is the person running the invite; bulk invites are attributed to them
  # on the notification (and the ahoy event). Pass a User, e.g. the operator:
  # BulkInviteService.call(ids: [1, 2, 3], sender: User.find_by(email: "you@awbw.org"))
  # BulkInviteService.call(ids: [1, 2, 3], dry_run: true)
  def self.call(ids:, sender: nil, dry_run: false)
    new(ids: ids, sender: sender, dry_run: dry_run).call
  end

  def initialize(ids:, sender: nil, dry_run: false)
    @ids = Array(ids).map(&:to_i)
    @sender = sender
    @dry_run = dry_run
    @results = if dry_run
      { dry_run_would_send_ids: [], missing_ids: [], already_invited_ids: [] }
    else
      { sent_ids: [], failed: [], missing_ids: [], already_invited_ids: [] }
    end
  end

  def call
    users = User.where(id: ids).includes(:roles)
    @results[:missing_ids] = ids - users.pluck(:id)

    log "Warning: IDs not found: #{results[:missing_ids].join(", ")}" if results[:missing_ids].any?

    if users.none?
      log "No users found."
      return results
    end

    with_access, invitable = users.partition(&:basic_access?)

    if with_access.any?
      @results[:already_invited_ids] = with_access.map(&:id)
      log "Already have basic access (skipping): #{with_access.map { |u| "#{u.id}: #{u.name} <#{u.email}>" }.join(", ")}"
    end

    if invitable.empty?
      log "No users to invite."
      return results
    end

    log sender ? "Attributing invites to #{sender.name} <#{sender.email}>" : "Warning: no sender — invites will show as sent by AWBW Portal."

    log "Found #{invitable.size} users to invite:"
    invitable.each { |u| log "  #{u.id}: #{u.name} <#{u.email}>" }

    if dry_run
      invitable.each { |u| results[:dry_run_would_send_ids] << u.id }
      log "DRY RUN — no invitations sent."
      return results
    end

    total = invitable.size
    invitable.each.with_index(1) do |user, index|
      invite_user(user, index, total)
    end

    log "Done. Sent: #{results[:sent_ids].size}, Failed: #{results[:failed].size}"
    results[:failed].each { |e| log "  FAILED: #{e[:email]} — #{e[:error]}" }

    results
  end

  private

  def invite_user(user, index, total)
    User.transaction do
      GrantAndNotify.call(user, sender: sender, bulk: true)
    end

    results[:sent_ids] << user.id
    log "  Invited #{user.email} (#{index}/#{total})"
  rescue => e
    results[:failed] << { id: user.id, error: e.message }
    log "  FAILED #{user.email}: #{e.message} (#{index}/#{total})"
  end

  def log(message)
    puts message
  end
end
