class Cosmos::Tools::AssignTeamTool < Cosmos::Tools::BasePublicTool
  description 'Route the conversation to a team. Use it only when your instructions name the team to route to, ' \
              'then hand off the conversation if your instructions say so'
  parameter :team_name, type: 'string', description: 'The name of the team, exactly as written in your instructions'

  def perform(tool_context, team_name:)
    conversation = find_conversation(tool_context.state)
    return failure_result('Conversation not found', tool_context.state) unless conversation

    team = account_scoped(Team).find_by(name: team_name.to_s.strip.downcase)
    return failure_result("Team not found. Teams: #{account_scoped(Team).pluck(:name).join(', ')}", tool_context.state) unless team

    conversation.update!(team: team)
    log_tool_usage('assigned_team', conversation_id: conversation.id, team: team.name)

    "Conversation ##{conversation.display_id} routed to team '#{team.name}'"
  end
end
