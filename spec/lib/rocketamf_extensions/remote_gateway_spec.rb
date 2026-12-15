require_relative '../../rails_helper'
require 'rocketamf_extensions/remote_gateway'

RSpec.describe RocketAMFExtensions::RemoteGateway::Request do
  let(:gateway) { RocketAMFExtensions::RemoteGateway.new("https://example.com/amfphp/gateway.php") }
  let(:request) { gateway.service("CustomPetService").action("getViewerData").request(["example"]) }

  # Serialize a response envelope like the AMFPHP gateway sends back.
  def amf_response(data)
    envelope = RocketAMF::Envelope.new
    envelope.messages << RocketAMF::Message.new("/1/onStatus", "", data)
    envelope.serialize
  end

  context "when the gateway returns an AMFPHP runtime error" do
    before do
      allow(request).to receive(:send_request).and_return(amf_response({
        "description" => "Unable to find body artwork for this combination.",
        "details" => "CPSharedConfigService.inc",
        "level" => "User Error",
        "line" => 107.0,
        "code" => "AMFPHP_RUNTIME_ERROR",
      }))
    end

    it "raises the gateway's own AMFError, with the description as the message" do
      expect { request.post }.to raise_error(
        RocketAMFExtensions::RemoteGateway::AMFError,
        "Unable to find body artwork for this combination."
      ) { |e| expect(e.code).to eq "AMFPHP_RUNTIME_ERROR" }
    end

    it "is reported by Neopets::CustomPets as a DownloadError" do
      expect { Neopets::CustomPets.send(:send_amfphp_request, request) }.
        to raise_error(Neopets::CustomPets::DownloadError,
          "Unable to find body artwork for this combination.")
    end
  end
end
