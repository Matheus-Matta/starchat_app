class Cosmos::Documents::CrawlJob < ApplicationJob
  queue_as :low

  def perform(document)
    # A link that ends in .pdf or .csv has no file to process: it is crawled like any page.
    if document.pdf_file.attached?
      perform_file_processing(document)
    elsif InstallationConfig.find_by(name: 'COSMOS_FIRECRAWL_API_KEY')&.value.present?
      perform_firecrawl_crawl(document)
    else
      perform_simple_crawl(document)
    end
  end

  private

  include Cosmos::FirecrawlHelper

  def perform_file_processing(document)
    # The model reads only PDFs as files, so a spreadsheet goes in as text.
    if Cosmos::Documents::SpreadsheetTextService.spreadsheet?(document)
      document.update!(content: Cosmos::Documents::SpreadsheetTextService.new(document).text, status: :available)
    else
      Cosmos::Llm::FileProcessingService.new(document).process
      document.update!(status: :available)
    end
  rescue StandardError => e
    Rails.logger.error I18n.t('cosmos.documents.file_processing_failed', document_id: document.id, error: e.message)
    raise # Re-raise to let job framework handle retry logic
  end

  def perform_simple_crawl(document)
    page_links = Cosmos::Tools::SimplePageCrawlService.new(document.external_link).page_links

    page_links.each do |page_link|
      Cosmos::Tools::SimplePageCrawlParserJob.perform_later(
        assistant_id: document.assistant_id,
        page_link: page_link
      )
    end

    Cosmos::Tools::SimplePageCrawlParserJob.perform_later(
      assistant_id: document.assistant_id,
      page_link: document.external_link
    )
  end

  def perform_firecrawl_crawl(document)
    cosmos_usage_limits = document.account.usage_limits[:cosmos] || {}
    document_limit = cosmos_usage_limits[:documents] || {}
    crawl_limit = [document_limit[:current_available] || 10, 500].min

    Cosmos::Tools::FirecrawlService
      .new
      .perform(
        document.external_link,
        firecrawl_webhook_url(document),
        crawl_limit
      )
  end

  def firecrawl_webhook_url(document)
    webhook_url = Rails.application.routes.url_helpers.starchat_webhooks_firecrawl_url

    "#{webhook_url}?assistant_id=#{document.assistant_id}&token=#{generate_firecrawl_token(document.assistant_id, document.account_id)}"
  end
end
