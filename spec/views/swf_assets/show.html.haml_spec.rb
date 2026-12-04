require_relative '../../rails_helper'

RSpec.describe "swf_assets/show", type: :view do
	fixtures :zones

	def create_swf_asset(**attributes)
		SwfAsset.create!(type: "object", remote_id: 12345,
			url: "https://images.neopets.com/12345.swf",
			zone: zones(:background), body_id: 0, zones_restrict: "",
			manifest_url: "https://images.neopets.com/manifest.json",
			**attributes)
	end

	before do
		# Our stylesheets and scripts aren't built in specs, so stub their tags.
		allow(view).to receive(:stylesheet_link_tag).and_return("")
		allow(view).to receive(:javascript_include_tag).and_return("")
	end

	it "shows the asset's image, if it has one" do
		allow(NeopetsMediaArchive).to receive(:load_file).and_return({
			content: {cpmanifest: {assets: [{asset_data: [
				{file_ext: "png", url: "cp/items/data/12345.png"},
			]}]}}.to_json,
			source: "network",
		})
		assign :swf_asset, create_swf_asset

		render

		image = Nokogiri::HTML(rendered).at_css("img#asset-image")
		expect(image["src"]).
			to eq("https://images.neopets.com/cp/items/data/12345.png")
	end

	it "renders without an image, if the asset has none" do
		# No manifest, and no legacy image either.
		allow(NeopetsMediaArchive).to receive(:load_file).
			and_raise(NeopetsMediaArchive::ResponseNotOK.new(404))
		assign :swf_asset, create_swf_asset(has_image: false)

		render

		expect(Nokogiri::HTML(rendered).css("img")).to be_empty
	end
end
