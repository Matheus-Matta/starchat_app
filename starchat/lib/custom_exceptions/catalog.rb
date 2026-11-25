module CustomExceptions::Catalog
  # A cart change the catalog doesn't allow; the message tells the agent or Cosmos why.
  class CartError < CustomExceptions::Base
    def message
      I18n.t("errors.catalog.cart.#{@data[:reason]}", **@data.except(:reason))
    end

    def to_hash
      { error: message }
    end

    def http_status
      :unprocessable_entity
    end
  end

  # An order step the order's situation doesn't allow.
  class OrderError < CartError
    def message
      I18n.t("errors.catalog.order.#{@data[:reason]}", **@data.except(:reason))
    end
  end

  # A sales step out of order, or a choice the step doesn't offer.
  class FlowError < CartError
    def message
      I18n.t("errors.catalog.flow.#{@data[:reason]}", **@data.except(:reason))
    end
  end

  # Payment settings or a checkout the account can't use.
  class PaymentError < CartError
    def message
      I18n.t("errors.catalog.payment.#{@data[:reason]}", **@data.except(:reason))
    end
  end
end
