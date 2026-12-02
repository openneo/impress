require_relative '../rails_helper'
require_relative '../support/account_data_helpers'

RSpec.describe NeopetsPageImportTasksController, :account_data, type: :controller do
  include Devise::Test::ControllerHelpers

  let(:auth_user) { create_account("Alice") }
  let(:user) { auth_user.user }

  before do
    # Rails lazy-loads routes in tests, but Devise only sets up its session
    # serialization once `devise_for` runs, which `sign_in` depends on.
    Rails.application.reload_routes_unless_loaded
    @request.env["devise.mapping"] = Devise.mappings[:auth_user]
    sign_in auth_user, scope: :auth_user
  end

  def import_gallery_with_unknown_items(count)
    item_refs = (1..count).map do |i|
      NeopetsPage::ItemRef.new(nil, "//images.neopets.com/items/unknown_#{i}.gif",
                               "Unknown Item #{i}", 1)
    end
    allow_any_instance_of(NeopetsPage).to receive(:item_refs).and_return(item_refs)
    allow_any_instance_of(NeopetsPage).to receive(:last?).and_return(false)

    post :create, params: {
      page_type: "gallery",
      expected_index: 1,
      neopets_page: {source: "<html></html>"},
      neopets_page_import_task: {list_id: "true"},
    }
  end

  describe "POST #create" do
    def import_closet(source)
      post :create, params: {
        page_type: "closet",
        expected_index: 1,
        neopets_page: {source:},
        neopets_page_import_task: {list_id: "true"},
      }
    end

    it "shows the parse error when the closet JSON isn't an object" do
      import_closet('[{"obj_info_id": 1}]')

      expect(response).to have_http_status(:ok)
      expect(response).to render_template(:new)
      expect(flash[:alert]).to be_present
    end

    it "shows the parse error when the closet source isn't JSON" do
      import_closet("<html></html>")

      expect(response).to render_template(:new)
      expect(flash[:alert]).to be_present
    end

    it "names every unknown item when there are only a few" do
      import_gallery_with_unknown_items(3)

      expect(response).to have_http_status(:redirect)
      expect(flash[:notice]).to include(
        "Unknown Item 1, Unknown Item 2, and Unknown Item 3")
    end

    it "keeps the flash small when a page has many unknown items" do
      import_gallery_with_unknown_items(1000)

      expect(response).to have_http_status(:redirect)
      expect(flash[:notice]).to include("1000 items we didn't recognize")
      expect(flash[:notice]).to include("Unknown Item 10, and 990 others")
      expect(flash[:notice]).not_to include("Unknown Item 11")
      # The session cookie, which holds the flash, maxes out at 4KB.
      expect(flash[:notice].bytesize).to be < 1000
    end
  end
end
