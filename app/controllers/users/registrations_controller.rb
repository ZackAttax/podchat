class Users::RegistrationsController < Devise::RegistrationsController
  def destroy
    confirmation = params.permit(account_deletion: [:confirmation]).dig(:account_deletion, :confirmation)
    return render_deletion_error("Type DELETE to confirm account deletion.") unless confirmation == "DELETE"

    begin
      resource.delete_account!
    rescue ActiveRecord::RecordNotFound
      # Another authenticated request already deleted this account.
    rescue ActiveRecord::RecordNotDestroyed, ActiveRecord::StatementInvalid => error
      Rails.error.report(error, handled: true)
      return render_deletion_error("Your account could not be deleted. Please try again.")
    end

    Devise.sign_out_all_scopes ? sign_out : sign_out(resource_name)
    reset_session
    set_flash_message!(:notice, :destroyed)
    redirect_to after_sign_out_path_for(resource_name), status: :see_other
  end

  private

  def render_deletion_error(message)
    flash.now[:alert] = message
    set_minimum_password_length
    render :edit, formats: [:html], status: :unprocessable_content
  end
end
