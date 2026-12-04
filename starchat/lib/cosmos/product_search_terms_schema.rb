# What the customer wants to buy, as short terms to search the catalog with.
class Cosmos::ProductSearchTermsSchema < Schematist::Schema
  array :terms,
        description: 'Up to 3 short catalog search terms (product type, model, color or code) for what the customer wants. ' \
                     'Empty when the customer is not looking for a product.',
        max_items: 3 do
    string max_length: 40
  end
end
