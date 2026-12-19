require_relative '../rails_helper'

RSpec.describe Color do
	fixtures :colors

	describe '#to_param' do
		it("uses name when possible") do
			expect(colors(:blue).to_param).to eq "Blue"
		end

		it("uses spaces for multi-word names") do
			expect(colors(:swamp_gas).to_param).to eq "Swamp Gas"
		end

		it("uses IDs for new colors") do
			expect(Color.new(id: 12345).to_param).to eq "12345"
		end
	end

	describe ".find_or_create_placeholder!" do
		before { allow(DiscordNotifier).to receive(:notify_placeholder_color) }

		it("returns the color if we have it, without notifying") do
			expect(Color.find_or_create_placeholder!(colors(:blue).id)).
				to eq colors(:blue)
			expect(DiscordNotifier).not_to have_received(:notify_placeholder_color)
		end

		describe "for a color we don't have" do
			subject(:color) { Color.find_or_create_placeholder!(12345) }

			it("creates it, with a placeholder name") do
				expect(color).to be_persisted
				expect(color.id).to eq 12345
				expect(color.name).to eq "color 12345"
				expect(color.human_name).to eq "Color 12345"
				expect(color).to be_placeholder_name
				expect(color.basic).to be false
				expect(color.standard).to be false
			end

			it("notifies Discord, so a human can name it") do
				color
				expect(DiscordNotifier).to have_received(:notify_placeholder_color).
					with(color).once
			end

			it("uses the other request's color if it creates it first, " +
				"without notifying") do
				Color.create!(id: 12345, name: "color 12345", basic: false,
					standard: false)
				allow(Color).to receive(:find_by).and_call_original
				allow(Color).to receive(:find_by).with(id: 12345).and_return(nil)
				expect(color).to eq Color.find(12345)
				expect(DiscordNotifier).not_to have_received(:notify_placeholder_color)
			end

			it("only notifies once") do
				color
				Color.find_or_create_placeholder!(12345)
				expect(DiscordNotifier).to have_received(:notify_placeholder_color).once
			end
		end
	end

	describe ".param_to_id" do
		it("looks up by name") do
			expect(Color.param_to_id("blue")).to eq colors(:blue).id
		end

		it("is case-insensitive for name") do
			expect(Color.param_to_id("bLUe")).to eq colors(:blue).id
		end

		it("returns ID when the param is just a number, even if it doesn't exist") do
			expect(Color.param_to_id("123456")).to eq 123456
		end

		it("raises RecordNotFound if no name matches") do
			expect { Color.param_to_id("nonexistant") }.
				to raise_error ActiveRecord::RecordNotFound
		end
	end
end
