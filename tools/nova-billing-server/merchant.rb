# frozen_string_literal: true
# Loaded by the AXIOM API process only, before bin/api starts Rack.
require_relative '../apps/payment-core/lib/axiom/interfaces/http/app'

module Axiom
  module NovaOrderLookup
    # Rack hands us ASCII-8BIT headers but UTF-8 route parameters. Older
    # sqlite3 bindings persisted the former as BLOB, invisible to a TEXT lookup.
    def nova_order(customer_id, request_id)
      key = request_id.encode(Encoding::UTF_8)
      sql.get_first_row(<<~SQL, [customer_id, key, key])
        SELECT p.* FROM nova_orders n JOIN payments p ON p.id=n.payment_id AND p.customer_id=n.customer_id
        WHERE n.customer_id=? AND n.request_id IN (?,CAST(? AS BLOB))
      SQL
    end

    def reserve(row, action_id: nil, request_id: nil)
      super(row, action_id: action_id, request_id: request_id&.encode(Encoding::UTF_8))
    end
  end
  PaymentStore.prepend(NovaOrderLookup)

  module NovaOperations
    def nova_ready
      raise Error.new(503, 'Merchant unavailable', code: 'gateway_unavailable') unless ready?
      pops = @bridge.request('/api/merchant/qris-pops')['data']
      raise Error.new(502, 'Invalid payment configuration') unless pops.is_a?(Array)
      pops.any? do |p|
        p['merchant_id'] == @config.merchant_id && p['status'] == 'active' &&
          (!p.dig('gopay', 'aspi_qr_string').to_s.empty? || p.dig('gopay', 'product_identifier') == 'EDC')
      end
    end

    def nova_cancel(row)
      observation = @bridge.request('/api/payment/cancel/' + URI.encode_www_form_component(row['trx_id']), {})
      updated = apply(row, observation)
      {payment: view(updated), outcome: updated['status'] == 'PAID' ? 'settlement' : observation['status']}
    end

    def apply(row, observed)
      return super unless observed['status'] == 'pending' && (observed['qr_string'] || row['qr']).to_s.empty?
      image = observed.slice('qr_image_url', 'qr_base64', 'qris_base64').compact
      return super if image.empty?
      # The bridge has already verified merchant, payment type and provider ID.
      # Leave the raw QR column empty: only Nova's scanner can validate an image.
      id = observed['transaction_id']
      valid = observed['order_id'] == row['trx_id'] && observed['currency'] == 'IDR' &&
              observed['amount'].is_a?(Integer) && observed['amount'] == row['amount'] &&
              id.is_a?(String) && !id.empty? && (!row['provider_id'] || row['provider_id'] == id)
      raise Error.new(502, 'Payment identity mismatch') unless valid
      raw = observed['expires_at'].to_s
      raw = raw.tr(' ', 'T') + 'Z' if raw.match?(/\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\d\z/)
      expiry = (Time.iso8601(raw).to_r * 1000).to_i
      updated = store.apply(row['id'], observed, expiry <= Axiom.now ? 'EXPIRED' : 'PENDING', expiry, '', nil)
      updated['status'] == 'PENDING' ? updated.merge('nova_image' => image.merge('transaction_id' => id)) : updated
    rescue ArgumentError
      raise Error.new(502, 'Invalid expiry')
    end

    # verify() uses view without qr:true; public_view is separate and must
    # never expose the image. The transient image is never persisted as text.
    def view(row, qr: false)
      data = super
      data.merge!(row['nova_image']) if row['nova_image']
      data
    end
  end
  Payments.prepend(NovaOperations)

  class App
    get('/api/nova-capabilities') do
      customer!
      raise Error.new(403, 'Customer key required') unless @user && request.env['HTTP_X_API_KEY'] && !@master
      answer(data: {qris: payments.nova_ready})
    end
    post('/api/nova-orders/:id/cancel') do
      customer!
      key = nova_key!(params['id'])
      row = payments.store.nova_order(@user['id'], key)
      raise Error.new(404, 'Order not found', code: 'nova_order_missing') unless row
      input = request_data
      unless input['qris_id'] == row['id'] && input['trx_id'] == row['trx_id'] && input['amount'] == row['amount']
        raise Error.new(409, 'Order mismatch')
      end
      answer(data: payments.nova_cancel(row))
    end
  end
end
