require_relative '../rails_helper'
require_relative '../support/mocks/custom_pets'

RSpec.describe PetsController, type: :controller do
	include Devise::Test::ControllerHelpers

	fixtures :colors, :species, :zones

	describe "GET #load" do
		context "when another request saves the same new item first" do
			before do
				# Model the pet once, so only its items will be new, like in the
				# original report. Then forget the pet and its items.
				Pet.load("matts_bat").save!
				Pet.delete_all
				ParentSwfAssetRelationship.delete_all
				Item.delete_all

				# Load the pet like normal, but before we save it, have another
				# request model a different pet wearing the same new items.
				original_load = Pet.method(:load)
				calls = 0
				allow(Pet).to receive(:load) do |name, **options|
					pet = original_load.call(name, **options)
					calls += 1
					if calls == 1
						other_pet = original_load.call(name, **options)
						other_pet.name = "other_pet"
						other_pet.save!
					end
					pet
				end
			end

			it "loads the pet again and saves it, instead of crashing" do
				get :load, params: {name: "matts_bat"}

				expect(Pet).to have_received(:load).twice
				expect(response).to have_http_status(:redirect)
				expect(Pet.where(name: "matts_bat").count).to eq 1
				expect(Item.where(id: [39552, 53874, 71706]).count).to eq 3
			end

			it "also recovers when signed in, without crediting their items" do
				auth_user = AuthUser.create!(name: "race-tester",
					email: "race-tester@example.com", password: "password123",
					password_confirmation: "password123")
				user = User.create!(name: "race-tester", auth_server_id: 1,
					remote_id: auth_user.id)
				allow(controller).to receive(:current_user).and_return(user)

				expect { get :load, params: {name: "matts_bat"} }.
					not_to change { Contribution.count }
				expect(response).to have_http_status(:redirect)
				expect(Pet.where(name: "matts_bat").count).to eq 1
			end
		end

		context "when saving keeps hitting a unique index" do
			before do
				allow_any_instance_of(Pet).to receive(:save!).
					and_raise(ActiveRecord::RecordNotUnique)
			end

			it "gives up after one retry" do
				allow(Pet).to receive(:load).and_call_original

				expect { get :load, params: {name: "matts_bat"} }.
					to raise_error(ActiveRecord::RecordNotUnique)
				expect(Pet).to have_received(:load).twice
			end
		end
	end
end
