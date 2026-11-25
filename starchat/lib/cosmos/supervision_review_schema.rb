class Cosmos::SupervisionReviewSchema < RubyLLM::Schema
  array :violations, description: 'The supervision rules the agent message breaks; empty when it follows all of them' do
    object do
      string :rule, description: 'The broken rule, copied exactly as it was given'
      string :explanation, description: 'One short sentence on what in the message breaks it'
    end
  end
  string :better_reply, description: 'How the agent could have written the message following every rule, in the conversation language; ' \
                                     'empty when there are no violations'
end
