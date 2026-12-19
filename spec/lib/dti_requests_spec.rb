require 'webmock/rspec'
require_relative '../rails_helper'

RSpec.describe DTIRequests do
	let(:url) { "https://images.neopets.com/example.json?secret=1" }

	[
		OpenSSL::SSL::SSLError.new("tlsv1 alert internal error"),
		Socket::ResolutionError.new("getaddrinfo failed"),
		EOFError.new("end of file reached"),
		Errno::ECONNRESET.new,
	].each do |connection_error|
		it "wraps #{connection_error.class} in a ConnectionError" do
			stub_request(:get, url).to_raise(connection_error)

			expect { Sync { DTIRequests.get(url) { |r| r.read } } }.
				to raise_error(DTIRequests::ConnectionError) { |error|
					expect(error.cause).to be_a(connection_error.class)
					expect(error.message).to include("https://images.neopets.com/example.json")
					expect(error.message).not_to include("secret")
				}
		end
	end

	it "wraps connection errors from POST requests too" do
		stub_request(:post, url).to_raise(Errno::ECONNREFUSED)

		expect { Sync { DTIRequests.post(url, [], "body") { |r| r.read } } }.
			to raise_error(DTIRequests::ConnectionError)
	end

	it "leaves other errors from the caller's block alone" do
		stub_request(:get, url).to_return(body: "hi")

		expect { Sync { DTIRequests.get(url) { raise Errno::ENOSPC } } }.
			to raise_error(Errno::ENOSPC)
	end
end
