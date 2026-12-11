module Events
  class BulkPaymentFormSubmissionsController < ApplicationController
    include SearchEngineHideable
    skip_before_action :authenticate_user!, only: [ :new, :create, :show, :ticket, :resend_confirmation ]
    before_action :noindex!, only: [ :new, :create, :show, :ticket, :resend_confirmation ]
    before_action :set_event, only: [ :new, :create, :show ]
    before_action :set_form, only: [ :new, :create ]
    rate_limit to: 10, within: 1.minute, only: :create,
      with: -> { redirect_to new_event_bulk_payment_path(@event), alert: "Too many submissions — please wait a minute." }

    def new
      authorize! :form_submission

      prepare_new_form
    end

    def create
      authorize! :form_submission

      if Honeypot.tripped?(params, :bulk_payment)
        redirect_to new_event_bulk_payment_path(@event)
        return
      end

      @form_params = params.dig(:bulk_payment, :form_fields)&.to_unsafe_h || {}

      @field_errors = validate_required_fields
      if @field_errors.any?
        prepare_new_form
        render :new, status: :unprocessable_content
        return
      end

      Current.source = "bulk_payment"
      result = EventRegistrationServices::BulkPayment.call(
        event: @event,
        form: @form,
        form_params: @form_params,
        person: current_user&.person
      )

      if result.success?
        if @event.cost_cents.to_i > 0 && credit_card_payment?(@form_params) && result.form_submission.payment.nil?
          checkout_session = create_stripe_checkout_session(result.form_submission)
          redirect_to checkout_session.url, allow_other_host: true, status: :see_other
        else
          redirect_to bulk_payment_ticket_path(result.form_submission.slug),
                      notice: "Your payment information has been submitted."
        end
      else
        prepare_new_form
        flash.now[:alert] = result.errors.join(", ")
        render :new, status: :unprocessable_content
      end
    end

    def show
      slug = params[:slug]
      if slug.present?
        @submission = FormSubmission.bulk_payment
                                    .find_by!(slug: slug, event_id: @event.id)
      else
        @submission = FormSubmission.bulk_payment.find_by!(id: params[:submission_id], event_id: @event.id)
      end
      authorize! @submission, context: { slug: slug }

      @event = @event.decorate
    end

    def ticket
      @submission = FormSubmission.bulk_payment.find_by!(slug: params[:slug])
      authorize! @submission, context: { slug: params[:slug] }

      @payment = @submission.payment
      @event = @submission.event.decorate
    end

    def resend_confirmation
      @submission = FormSubmission.bulk_payment.find_by!(slug: params[:slug])
      authorize! @submission, to: :show?, context: { slug: params[:slug] }

      payer_email = @submission.person&.preferred_email.presence ||
                    @submission.answers_by_identifier["primary_email"]&.strip

      if payer_email.present?
        NotificationServices::CreateNotification.call(
          noticeable: @submission,
          person: @submission.person,
          kind: :bulk_payment_confirmation,
          recipient_role: :person,
          recipient_email: payer_email,
          notification_type: 0
        )
        redirect_to bulk_payment_ticket_path(@submission.slug), notice: "Confirmation email sent."
      else
        redirect_to bulk_payment_ticket_path(@submission.slug),
                    alert: "No email address on file to send the confirmation to."
      end
    end

    private

    def prepare_new_form
      @form_fields = visible_form_fields
      @event = @event.decorate
      @attendees_field = @form.form_fields.find_by(field_identifier: "bulk_payment_attendees")
      @registration = current_registration
    end

    def current_registration
      person = current_user&.person
      return unless person

      @event.event_registrations.find_by(registrant_id: person.id)
    end

    def visible_form_fields
      scope = @form.form_fields.reorder(position: :asc)

      if current_user
        logged_out_only_ids = scope.where(visibility: :logged_out_only).ids
        scope = scope.where.not(id: logged_out_only_ids) if logged_out_only_ids.any?
      end

      scope
    end

    def set_event
      @event = Event.find(params[:event_id])
    end

    def set_form
      @form = @event.bulk_payment_form
      unless @form
        redirect_to event_path(@event), alert: "#{Form::BULK_PAYMENT_PUBLIC_NAME} form is not available for this event."
      end
    end

    def validate_required_fields
      # The nested attendees field is validated separately, so exclude it here.
      fields = visible_form_fields.reject { |field| field.field_identifier == "bulk_payment_attendees" }
      FormAnswerValidator.call(fields, @form_params)
    end

    def credit_card_payment?(form_params)
      payment_method_field = @form.form_fields.find_by(field_identifier: "payment_method")
      return false unless payment_method_field

      form_params[payment_method_field.id.to_s]&.downcase == FormBuilderService::PAYMENT_METHOD_PAY_NOW.downcase
    end

    def create_stripe_checkout_session(submission)
      person = submission.person
      unit_amount = @event.cost_cents

      count_field = @form.form_fields.find_by(field_identifier: "number_of_attendees")
      qty = count_field ? @form_params[count_field.id.to_s].to_i : 1
      qty = 1 if qty < 1

      metadata = stripe_metadata(
        form_submission_id: submission.id,
        event_id: @event.id,
        number_of_attendees: qty
      )

      person.set_payment_processor :stripe

      person.payment_processor.checkout(
        mode: "payment",
        metadata: metadata,
        payment_intent_data: { metadata: metadata, description: "Training Fee: #{@event.title}" },
        line_items: [ {
          price_data: {
            currency: "usd",
            product_data: { name: "#{Form::BULK_PAYMENT_PUBLIC_NAME} (#{qty} attendees): #{@event.title}" },
            unit_amount: unit_amount
          },
          quantity: qty
        } ],
        success_url: bulk_payment_ticket_url(submission.slug, checkout: "success"),
        cancel_url: bulk_payment_ticket_url(submission.slug, checkout: "cancelled")
      )
    end
  end
end
