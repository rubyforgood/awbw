class PasswordlessTokenPurgeJob < ApplicationJob
  queue_as :default

  def perform
    PasswordlessToken.purgeable.delete_all
  end
end
