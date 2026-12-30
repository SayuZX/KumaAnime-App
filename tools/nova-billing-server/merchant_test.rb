# frozen_string_literal: true
require 'tmpdir'
require 'securerandom'
require 'json'
require 'bundler/setup'
require 'rack/mock'

Dir.mktmpdir do |dir|
  ENV.update('DATA_DIR'=>dir, 'API_KEY'=>SecureRandom.hex(32), 'GOPAY_MERCHANT_ID'=>'sandbox', 'RACK_ENV'=>'test',
             'MERCHANT_CONNECTION_FILE'=>File.join(dir, 'absent'))
  require_relative 'merchant'
  app = Axiom::App
  gateway = app.settings.payments_service
  db = app.settings.database
  db.connection.execute('INSERT INTO customers(id,username,email,password_hash,password_salt,created_at) VALUES(?,?,?,?,?,?)',
                        ['nova', 'nova', 'nova@example.test', 'unused', 'unused', Axiom.now])
  key = app.settings.auth_service.create_key('nova', {'name'=>'integration'})[:secret]
  client = Rack::MockRequest.new(app)
  current = nil
  active = true
  bridge = Object.new
  bridge.define_singleton_method(:request) do |path, body = nil|
    case path
    when '/api/merchant/user-config' then {'merchant'=>{'id'=>'sandbox'}}
    when '/api/merchant/qris-pops' then {'data'=>[{'status'=>active ? 'active' : 'inactive', 'merchant_id'=>'sandbox', 'gopay'=>{'product_identifier'=>'EDC'}}]}
    when '/api/payment/generate-qris'
      raise 'duplicate provider POST' if current
      current = {'transaction_id'=>SecureRandom.uuid,'order_id'=>body[:order_id],'amount'=>body[:amount],
                 'qr_image_url'=>'https://api.midtrans.com/v2/qris/test/qr-code','currency'=>'IDR',
                 'expires_at'=>Axiom.iso(Axiom.now+900000),'status'=>'pending'}
    when %r{\A/api/payment/cancel/} then current.merge('status'=>'cancel')
    else raise 'unexpected bridge request'
    end
  end
  gateway.instance_variable_set(:@bridge,bridge)
  id = SecureRandom.hex(20)
  request = lambda do |path, body = nil, status = 200|
    result = client.request(body ? 'POST' : 'GET', path, 'HTTP_X_API_KEY'=>key,
                            'HTTP_IDEMPOTENCY_KEY'=>id.b, 'CONTENT_TYPE'=>'application/json', input: JSON.generate(body || {}))
    raise "#{path}: #{result.status}" unless result.status == status
    JSON.parse(result.body)['data']
  end
  raise 'unauthorized access' if client.get('/api/nova-capabilities').status == 200
  raise 'missing active method' unless request.call('/api/nova-capabilities')['qris']
  active = false
  raise 'false activation' if request.call('/api/nova-capabilities')['qris']
  active = true
  order = request.call('/create-qris', {amount:3000})
  raise 'missing image' unless order['qr_image_url'] == current['qr_image_url']
  db.connection.execute('UPDATE nova_orders SET request_id=CAST(request_id AS BLOB)')
  raise 'legacy BLOB key not recovered' unless request.call("/api/nova-orders/#{id}")['payment']['trx_id'] == order['trx_id']
  raise 'new order on replay' unless request.call('/create-qris', {amount:3000})['qris_id'] == order['qris_id']
  request.call('/create-qris', {amount:3100}, 409)
  path = "/api/nova-orders/#{id}/cancel"
  request.call(path, order.merge('amount'=>3001), 409)
  result = request.call(path, order.slice('amount','qris_id','trx_id'))
  raise 'unconfirmed cancellation' unless result['payment']['status']=='EXPIRED' && result['outcome']=='cancel'
  raise 'double reservation' unless db.connection.get_first_value('SELECT count(*) FROM payments') == 1
  db.close
  puts 'AXIOM capabilities, BLOB recovery, image-only response, idempotency and verified void passed'
end
