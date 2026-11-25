require 'rails_helper'

RSpec.describe Cosmos::Documents::CrawlJob, type: :job do
  let(:document) { create(:cosmos_document, external_link: 'https://example.com/page') }
  let(:assistant_id) { document.assistant_id }
  let(:webhook_url) { Rails.application.routes.url_helpers.starchat_webhooks_firecrawl_url }

  describe '#perform' do
    context 'when COSMOS_FIRECRAWL_API_KEY is configured' do
      let(:firecrawl_service) { instance_double(Cosmos::Tools::FirecrawlService) }
      let(:account) { document.account }
      let(:token) { OpenSSL::HMAC.hexdigest('SHA256', 'test-key', "#{document.assistant_id}:#{document.account_id}") }

      before do
        allow(Cosmos::Tools::FirecrawlService).to receive(:new).and_return(firecrawl_service)
        allow(firecrawl_service).to receive(:perform)
        create(:installation_config, name: 'COSMOS_FIRECRAWL_API_KEY', value: 'test-key')
      end

      context 'with account usage limits' do
        before do
          allow(account).to receive(:usage_limits).and_return({ cosmos: { documents: { current_available: 20 } } })
        end

        it 'uses FirecrawlService with the correct crawl limit' do
          expect(firecrawl_service).to receive(:perform).with(
            document.external_link,
            "#{webhook_url}?assistant_id=#{assistant_id}&token=#{token}",
            20
          )

          described_class.perform_now(document)
        end
      end

      context 'when crawl limit exceeds maximum' do
        before do
          allow(account).to receive(:usage_limits).and_return({ cosmos: { documents: { current_available: 1000 } } })
        end

        it 'caps the crawl limit at 500' do
          expect(firecrawl_service).to receive(:perform).with(
            document.external_link,
            "#{webhook_url}?assistant_id=#{assistant_id}&token=#{token}",
            500
          )

          described_class.perform_now(document)
        end
      end

      context 'with no usage limits configured' do
        before do
          allow(account).to receive(:usage_limits).and_return({})
        end

        it 'uses default crawl limit of 10' do
          expect(firecrawl_service).to receive(:perform).with(
            document.external_link,
            "#{webhook_url}?assistant_id=#{assistant_id}&token=#{token}",
            10
          )

          described_class.perform_now(document)
        end
      end
    end

    context 'when COSMOS_FIRECRAWL_API_KEY is not configured' do
      let(:page_links) { ['https://example.com/page1', 'https://example.com/page2'] }
      let(:simple_crawler) { instance_double(Cosmos::Tools::SimplePageCrawlService) }

      before do
        allow(Cosmos::Tools::SimplePageCrawlService)
          .to receive(:new)
          .with(document.external_link)
          .and_return(simple_crawler)

        allow(simple_crawler).to receive(:page_links).and_return(page_links)
      end

      it 'enqueues SimplePageCrawlParserJob for each discovered link' do
        page_links.each do |link|
          expect(Cosmos::Tools::SimplePageCrawlParserJob)
            .to receive(:perform_later)
            .with(
              assistant_id: assistant_id,
              page_link: link
            )
        end

        # Should also crawl the original link
        expect(Cosmos::Tools::SimplePageCrawlParserJob)
          .to receive(:perform_later)
          .with(
            assistant_id: assistant_id,
            page_link: document.external_link
          )

        described_class.perform_now(document)
      end

      it 'uses SimplePageCrawlService to discover page links' do
        expect(simple_crawler).to receive(:page_links)
        described_class.perform_now(document)
      end
    end

    context 'when the document is an uploaded file' do
      let(:assistant) { create(:cosmos_assistant) }

      def file_document(content, filename, content_type)
        build(:cosmos_document, assistant: assistant, external_link: nil, status: :in_progress).tap do |document|
          document.pdf_file.attach(io: StringIO.new(content), filename: filename, content_type: content_type)
          document.save!
        end
      end

      it 'reads a CSV as its rows instead of sending it to the model as a PDF' do
        allow(Cosmos::Llm::FileProcessingService).to receive(:new)
        document = file_document("Plano,Preço\nBásico,10.0\nPro,25.5\n", 'planos.csv', 'text/csv')

        described_class.perform_now(document)

        document.reload
        expect(document).to be_available
        expect(document.content).to include('Plano | Preço', 'Básico | 10', 'Pro | 25.5')
        expect(Cosmos::Llm::FileProcessingService).not_to have_received(:new)
      end

      it 'sends a PDF to the model as a file' do
        processor = instance_double(Cosmos::Llm::FileProcessingService, process: nil)
        allow(Cosmos::Llm::FileProcessingService).to receive(:new).and_return(processor)
        document = file_document('%PDF-1.4', 'manual.pdf', 'application/pdf')

        described_class.perform_now(document)

        expect(processor).to have_received(:process)
        expect(document.reload).to be_available
      end
    end

    context 'when a link ends in .pdf but no file was uploaded' do
      let(:document) { create(:cosmos_document, external_link: 'https://example.com/manual.pdf') }

      it 'crawls the link instead of processing a missing file' do
        allow(Cosmos::Llm::FileProcessingService).to receive(:new)
        simple_crawler = instance_double(Cosmos::Tools::SimplePageCrawlService, page_links: [])
        allow(Cosmos::Tools::SimplePageCrawlService).to receive(:new).and_return(simple_crawler)

        described_class.perform_now(document)

        expect(Cosmos::Llm::FileProcessingService).not_to have_received(:new)
        expect(Cosmos::Tools::SimplePageCrawlParserJob).to have_been_enqueued.with(assistant_id: document.assistant_id,
                                                                                   page_link: document.external_link)
      end
    end
  end
end
