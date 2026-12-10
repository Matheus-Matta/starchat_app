json.id freight_table.id
json.name freight_table.name
json.kind freight_table.kind
json.lead_days freight_table.lead_days
json.origin_zip freight_table.origin_zip
json.price_per_km freight_table.price_per_km
json.fixed_fee freight_table.fixed_fee
json.min_value freight_table.min_value
json.max_distance_km freight_table.max_distance_km
json.reserve_value freight_table.reserve_value
json.position freight_table.position
json.active freight_table.active
json.zip_ranges freight_table.zip_ranges do |range|
  json.extract! range, :id, :zip_start, :zip_end, :value, :lead_days, :label
end
