class Api::V1::Profile::TrustedDevicesController < Api::BaseController
  include MFAEnforcementGuard

  before_action :check_user_mfa_enforcement, if: :authenticate_by_access_token?

  # Forgetting trusted devices bumps the trust version, invalidating every
  # device cookie issued so far; each device re-verifies on next sign-in.
  def destroy
    return head :not_found unless StarchatsApp.enterprise? && DeviceVerification.enabled?

    User.update_counters(current_user.id, device_trust_version: 1)
    head :ok
  end
end
