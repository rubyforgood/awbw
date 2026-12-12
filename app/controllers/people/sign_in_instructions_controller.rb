module People
  class SignInInstructionsController < ApplicationController
    before_action :set_person

    def create
      authorize! @person, to: :send_sign_in_instructions?

      result = GrantAndNotify.call(person: @person, sender: current_user)

      flash[result.sent? ? :notice : :alert] = result.message
      redirect_back_or_to person_path(@person)
    end

    private

    def set_person
      @person = Person.find(params[:person_id])
    end
  end
end
