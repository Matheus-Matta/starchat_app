class Cosmos::SupervisionReviewSchema < Schematist::Schema
  array :messages, description: 'The agent messages under review that break at least one rule; empty when all of them follow the rules' do
    object do
      integer :number, description: 'The number of the agent message, as marked in the conversation: 1 for [Agent message 1]'
      array :violations, description: 'The supervision rules the message breaks' do
        object do
          string :rule, description: 'The broken rule, copied exactly as it was given'
          string :explanation, description: 'One short sentence on what in the message breaks it'
        end
      end
      string :better_reply, description: 'How the agent could have written the message following every rule, in the conversation language'
    end
  end
end
