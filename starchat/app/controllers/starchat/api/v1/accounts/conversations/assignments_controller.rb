module Starchat::Api::V1::Accounts::Conversations::AssignmentsController
  private

  def render_agent(resource)
    return super unless resource.is_a?(Cosmos::Assistant)

    render partial: 'api/v1/models/cosmos/assistant_slim', formats: [:json], locals: { resource: resource }
  end
end
