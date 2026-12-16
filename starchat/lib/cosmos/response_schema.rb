# TODO: Wrap the schema lib under ai-agents
# So we can extend it as Agents::Schema
class Cosmos::ResponseSchema < Schematist::Schema
  string :reasoning, description: 'Brief basis for the answer'
  array :response_parts,
        description: 'Ordered parts of the reply; each part is sent to the customer as its own message. Use one part per subject. ' \
                     'Keep all customer-visible text within each part text field.',
        min_items: 1 do
    object do
      string :text, description: 'Customer-visible response text without citation markers or source URLs.', min_length: 1
      array :citation_indexes,
            description: 'Numeric citation indexes from FAQ results that support this text. Use an empty array when none apply.' do
        integer minimum: 1
      end
    end
  end
  array :quick_replies,
        description: 'Up to 3 short answers the customer can tap, when the reply asks them to choose. Empty when it does not.',
        max_items: 3 do
    string max_length: 20
  end
end
