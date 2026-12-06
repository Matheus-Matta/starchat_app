# The changes Copilot can propose. Each one runs only after the agent approves it in the Copilot panel.
module Cosmos::Copilot::Actions
  def self.all
    [Cosmos::Copilot::Actions::AddLabels, Cosmos::Copilot::Actions::AssignAgent, Cosmos::Copilot::Actions::AssignTeam,
     Cosmos::Copilot::Actions::SetStatus, Cosmos::Copilot::Actions::SetPriority, Cosmos::Copilot::Actions::AddPrivateNote,
     Cosmos::Copilot::Actions::SendReply, Cosmos::Copilot::Actions::SetCustomAttributes, Cosmos::Copilot::Actions::AddParticipants,
     Cosmos::Copilot::Actions::ApplySla, Cosmos::Copilot::Actions::Mute, Cosmos::Copilot::Actions::Unmute,
     Cosmos::Copilot::Actions::AddContactLabels, Cosmos::Copilot::Actions::SetContactAttributes, Cosmos::Copilot::Actions::BlockContacts,
     Cosmos::Copilot::Actions::UnblockContacts, Cosmos::Copilot::Actions::AddContactNote]
  end

  def self.find(name)
    action = all.find { |candidate| name == candidate::NAME }
    raise ArgumentError, "Unknown action #{name}. Available actions: #{all.map { |candidate| candidate::NAME }.join(', ')}" unless action

    action
  end

  def self.build(name, account:, user:, arguments:, proposal_values: {})
    find(name).new(account: account, user: user, arguments: arguments, proposal_values: proposal_values)
  end
end
