require_relative '../rails_helper'

# Requests for a format a page has no template for get a 406 (see
# spec/requests/unsupported_formats_spec.rb), but missing templates that are
# our own bugs should still raise, so they reach GlitchTip.
RSpec.describe ApplicationController, type: :controller do
	include Devise::Test::ControllerHelpers

	controller(ApplicationController) do
		def index
			render inline: "<%= render partial: 'nope/missing' %>", layout: false
		end

		def show
			render "nope/missing_template"
		end
	end

	before do
		# Our test routes replace Devise's, which define its auth helpers.
		allow(controller).to receive(:current_user).and_return(nil)
		routes.draw do
			get "anonymous" => "anonymous#index"
			get "anonymous/:id" => "anonymous#show"
		end
	end

	it "answers 406 when the template is missing for a non-HTML format" do
		get :show, params: {id: 1}, format: :json
		expect(response).to have_http_status(:not_acceptable)
	end

	it "still raises when the HTML template is missing" do
		expect { get :show, params: {id: 1} }.
			to raise_error(ActionView::MissingTemplate)
	end

	it "still raises when a partial is missing in an HTML render" do
		expect { get :index }.to raise_error(ActionView::Template::Error)
	end

	it "still raises when a partial is missing in a non-HTML render" do
		expect { get :index, format: :json }.
			to raise_error(ActionView::Template::Error)
	end
end
