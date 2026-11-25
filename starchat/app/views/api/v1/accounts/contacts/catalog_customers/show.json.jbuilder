json.contact_id @contact.id
json.person_type @profile.person_type
json.document @profile.document
json.document_formatted @profile.document && Catalog::Document.format(@profile.document)
json.document_source @profile.document_source
json.billing_same_as_delivery @profile.billing_same_as_delivery
json.addresses @contact.catalog_addresses, partial: 'api/v1/models/catalog/customer_address', as: :address
