json.id import.id
json.status import.status
json.file_name import.import_file.attached? ? import.import_file.filename.to_s : nil
json.total_records import.total_records
json.processed_records import.processed_records
json.processing_errors import.processing_errors
json.failed_records_url import.failed_records.attached? ? rails_blob_url(import.failed_records) : nil
json.initiated_by import.initiated_by&.slice(:id, :name)
json.created_at import.created_at
