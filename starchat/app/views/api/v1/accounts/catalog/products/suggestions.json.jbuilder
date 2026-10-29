json.payload @suggestions do |suggestion|
  json.kind suggestion[:kind]
  json.price suggestion[:price]
  json.rule_id suggestion[:rule].id
  json.product_id suggestion[:product].id
  json.name suggestion[:product].name
  json.variant do
    json.partial! 'api/v1/models/catalog/variant', variant: suggestion[:variant]
  end
end
