json.id address.id
json.extract! address, *Catalog::CustomerAddress::FIELDS
json.is_default address.is_default
json.is_billing address.is_billing
