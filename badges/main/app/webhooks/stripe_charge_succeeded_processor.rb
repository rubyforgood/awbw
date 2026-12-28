class StripeChargeSucceededProcessor
  def call(event)
    stripe_charge = event.data.object
    return unless stripe_charge.paid

    return if Payment.exists?(stripe_charge_id: stripe_charge.id)

    pay_charge = Pay::Charge.find_by(processor_id: stripe_charge.id)

    person = resolve_person(stripe_charge, pay_charge)

    PaymentServices::RecordStripeCharge.call(
      charge: stripe_charge,
      person:,
      pay_charge:,
      metadata: { stripe_charge: stripe_charge.to_hash }
    )
  end

  private

  def resolve_person(stripe_charge, pay_charge)
    person_from_pay_charge(pay_charge) ||
      person_from_email(stripe_charge) ||
      external_payer
  end

  def person_from_pay_charge(pay_charge)
    owner = pay_charge&.customer&.owner
    owner if owner.is_a?(Person)
  end

  def person_from_email(stripe_charge)
    emails = [
      stripe_charge.metadata&.[]("Supporter Email"),
      stripe_charge.billing_details&.email,
      stripe_charge.receipt_email
    ]

    emails.each do |email|
      person = person_by_unique_email(email)
      return person if person
    end

    person_by_unique_email(customer_email_from_stripe(stripe_charge.customer))
  end

  def person_by_unique_email(email)
    normalized = email.to_s.strip.downcase
    return if normalized.blank?

    matches = Person
      .where("LOWER(email) = :email OR LOWER(email_2) = :email", email: normalized)
      .limit(2)
      .to_a
    matches.first if matches.size == 1
  end

  def customer_email_from_stripe(customer_id)
    return unless customer_id

    customer = Stripe::Customer.retrieve(customer_id)
    customer&.email
  rescue Stripe::StripeError
    nil
  end

  def external_payer
    Person.external_payer
  end
end
