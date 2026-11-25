class Cosmos::Documents::ResponseBuilderJob < MutexApplicationJob
  queue_as :low

  LOCK_KEY = 'COSMOS_DOCUMENT_RESPONSE_BUILDER::%<document_id>d'.freeze
  # Paginated PDF generation runs several LLM calls in a row.
  LOCK_TIMEOUT = 15.minutes

  # A run for the same document is in flight; retry so the newest content still gets its FAQs.
  retry_on_lock_conflict wait: 1.minute, attempts: 15

  def perform(document, options = {})
    with_lock(format(LOCK_KEY, document_id: document.id), LOCK_TIMEOUT) do
      faqs = generate_faqs(document, options)
      # The generators return no FAQs when the LLM call fails, so keep the current ones rather than leave the document empty.
      next log_empty_generation(document) if faqs.blank?

      # Swap in one transaction so the assistant never searches a document with its FAQs half replaced.
      ActiveRecord::Base.transaction do
        reset_previous_responses(document)
        create_responses_from_faqs(faqs, document)
      end
    end
  end

  private

  def generate_faqs(document, options)
    if should_use_pagination?(document)
      generate_paginated_faqs(document, options)
    else
      generate_standard_faqs(document)
    end
  end

  def generate_paginated_faqs(document, options)
    service = build_paginated_service(document, options)
    faqs = service.generate
    store_paginated_metadata(document, service)
    faqs
  end

  def generate_standard_faqs(document)
    language = document.account.locale_english_name
    Cosmos::Llm::FaqGeneratorService.new(document.content.to_s, language, account: document.account).generate
  end

  def build_paginated_service(document, options)
    Cosmos::Llm::PaginatedFaqGeneratorService.new(
      document,
      pages_per_chunk: options[:pages_per_chunk],
      max_pages: options[:max_pages],
      language: document.account.locale_english_name
    )
  end

  def store_paginated_metadata(document, service)
    document.update!(
      metadata: (document.metadata || {}).merge(
        'faq_generation' => {
          'method' => 'paginated',
          'pages_processed' => service.total_pages_processed,
          'iterations' => service.iterations_completed,
          'timestamp' => Time.current.iso8601
        }
      )
    )
  end

  def create_responses_from_faqs(faqs, document)
    faqs.each { |faq| create_response(faq, document) }
  end

  def should_use_pagination?(document)
    # Auto-detect when to use pagination
    # For now, use pagination for PDFs with OpenAI file ID
    document.pdf_document? && document.openai_file_id.present?
  end

  def log_empty_generation(document)
    Rails.logger.warn("[COSMOS][Documents::ResponseBuilderJob] No FAQs generated for document=#{document.id}; keeping the existing ones")
  end

  def reset_previous_responses(response_document)
    response_document.responses.where(edited: false).destroy_all
  end

  def create_response(faq, document)
    document.responses.create!(
      question: faq['question'],
      answer: faq['answer'],
      assistant: document.assistant,
      documentable: document
    )
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error I18n.t('cosmos.documents.response_creation_error', error: e.message)
  end
end
