json.payload @quotes do |quote|
  json.table_id quote.table.id
  json.table_name quote.table.name
  json.value quote.value
  json.lead_days quote.lead_days
  json.distance_km quote.distance_km
  json.detail quote.detail
  json.error quote.error
end
