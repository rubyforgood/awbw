module AffiliationServices
  # Each batch of an ADR-0011 layer runs in its own transaction: a real run commits it, a dry run
  # rolls it back. No transaction spans the run, so a production console holds one batch at a time.
  module BatchTransaction
    private

    def in_batch_transaction
      ActiveRecord::Base.transaction(requires_new: true) do
        yield
        raise ActiveRecord::Rollback if @dry_run
      end
    end
  end
end
