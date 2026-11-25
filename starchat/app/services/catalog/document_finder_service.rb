# Finds the CPF or CNPJ of a contact that came without one, in what the account already
# has: an attribute holding it, or a message where the customer sent it. Only numbers with
# valid check digits count, and in messages only when written as a document (formatted,
# or next to "CPF", "CNPJ" or "documento"), so a phone number never passes for one.
class Catalog::DocumentFinderService
  ATTRIBUTE_KEY = /\A(cpf|cnpj|cpf_?cnpj|documento|document|tax_?id)\z/i
  FORMATTED = %r{\b(\d{3}\.\d{3}\.\d{3}-\d{2}|\d{2}\.\d{3}\.\d{3}/\d{4}-\d{2})\b}
  BARE = /\b(\d{11}|\d{14})\b/
  KEYWORD = /\b(cpf|cnpj|documento)\b/i
  MESSAGES_SCANNED = 200

  pattr_initialize [:contact!]

  def perform
    from_attributes || from_messages
  end

  private

  def from_attributes
    [contact.custom_attributes, contact.additional_attributes].each do |attributes|
      (attributes || {}).each do |key, value|
        return Catalog::Document.normalize(value) if key.to_s.match?(ATTRIBUTE_KEY) && document?(value)
      end
    end
    nil
  end

  # The latest document the customer sent wins.
  def from_messages
    contact_messages.each do |content|
      candidates = content.scan(FORMATTED).flatten
      candidates += content.scan(BARE).flatten if content.match?(KEYWORD)
      found = candidates.reverse.find { |candidate| document?(candidate) }
      return Catalog::Document.normalize(found) if found
    end
    nil
  end

  def contact_messages
    Message.where(sender: contact, message_type: :incoming).where.not(content: [nil, ''])
           .reorder(id: :desc).limit(MESSAGES_SCANNED).pluck(:content)
  end

  def document?(value)
    digits = Catalog::Document.normalize(value)
    Catalog::Document.valid?(digits) && !phone_digits.end_with?(digits.to_s)
  end

  def phone_digits
    @phone_digits ||= contact.phone_number.to_s.gsub(/\D/, '')
  end
end
