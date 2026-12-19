require_relative '../rails_helper'

# Some pages only have an HTML template. When a client asks them for another
# format, we should answer 406 Not Acceptable, not 500.
RSpec.describe "Requests for formats a page doesn't offer", type: :request do
	fixtures :zones

	let(:item) do
		Item.create!(name: "Test Hat", description: "A hat.",
		             thumbnail_url: "https://images.neopets.example/test.gif",
		             rarity: "Rare", rarity_index: 101, price: 0, weight_lbs: 1,
		             zones_restrict: "0" * 52)
	end

	let(:swf_asset) do
		SwfAsset.create!(type: "object", remote_id: 12345,
			url: "https://images.neopets.com/12345.swf",
			zone: zones(:background), body_id: 0, zones_restrict: "",
			# No manifest: the page's CSP header would otherwise go fetch it.
			manifest_url: nil)
	end

	it "answers 406 for an item's trades as JSON" do
		get "/items/#{item.id}/trades/seeking",
			headers: {"Accept" => "application/json"}
		expect(response).to have_http_status(:not_acceptable)
	end

	it "answers 406 for an asset page as JSON" do
		get "/swf-assets/#{swf_asset.id}.json"
		expect(response).to have_http_status(:not_acceptable)
	end
end
