module Admin
  # The single row of app-wide settings. See Setting for how each value falls back
  # to ENV, which is why the form shows the effective value as a placeholder.
  class SettingsController < ApplicationController
    def edit
      @setting = Setting.current
      authorize! @setting
      @external_payer = Person.find_by(external_payer: true)
    end

    def update
      @setting = Setting.current
      authorize! @setting

      if @setting.update(setting_params)
        redirect_to admin_settings_path, status: :see_other, notice: "Settings saved."
      else
        @external_payer = Person.find_by(external_payer: true)
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def setting_params
      params.require(:setting).permit(:organization_id, :info_email, :reply_to_email, :invoice_prefix,
                                      :return_address_id, :remittance_address_id, :contact_attention,
                                      :ce_administrator_id, :ce_administrator_title, :import_user_id,
                                      :participant_credit_person_id,
                                      :ce_provider_number, :ce_accreditation_abbreviation,
                                      :ce_accreditation_body, :ce_accreditation_url,
                                      :programs_email, :no_reply_email,
                                      :annual_membership_cents, :membership_renewal_window_days,
                                      :membership_autopay_window_days,
                                      :home_featured_stories_limit)
    end
  end
end
