class Color < ApplicationRecord
  has_many :pet_types
  has_many :alt_styles
  
  scope :alphabetical, -> { order(:name) }
  scope :basic, -> { where(basic: true) }
  scope :standard, -> { where(standard: true) }
  scope :nonstandard, -> { where(standard: false) }

  validates :name, presence: true
  
  def as_json(options={})
    {id: id, name: name, human_name: human_name}
  end

  def human_name
    if name
      name.split(' ').map { |word| word.capitalize }.join(' ')
    else
      I18n.translate('colors.default_human_name')
    end
  end

  def to_param
    name? ? human_name : id.to_s
  end

  def example_pet_type(preferred_species: nil)
    preferred_species ||= Species.first
    pet_types.order([Arel.sql("species_id = ? DESC"), preferred_species.id],
      "species_id ASC").first
  end

  def default_gender_presentation
    if name.downcase.ends_with? "boy"
      :masc
    elsif name.downcase.ends_with? "girl"
      :fem
    else
      nil
    end
  end

  # Pet Styles can come in colors that aren't real pet colors, which the
  # Rainbow Pool doesn't list (like #122, as of Dec 2026), and Neopets doesn't
  # tell us their names. So when we model a style in a color we don't have, we
  # create it with a placeholder name like "color 122", and ask a human (via
  # Discord) to name it. If the Rainbow Pool lists it someday, its import will
  # replace the placeholder name for us.
  def self.placeholder_name_for(id)
    "color #{id}"
  end

  def placeholder_name?
    name == Color.placeholder_name_for(id)
  end

  # Find the color with this ID, or create a placeholder for it (see above).
  def self.find_or_create_placeholder!(id)
    find_by(id:) || begin
      # If another request creates it first, use theirs.
      color = create_or_find_by!(id:) do |color|
        color.name = placeholder_name_for(id)
        color.basic = false
        color.standard = false
      end
      if color.previously_new_record?
        Rails.logger.info "Created placeholder color: #{color.human_name} (##{id})"
        DiscordNotifier.notify_placeholder_color(color)
      end
      color
    end
  end

  def self.param_to_id(param)
    param.match?(/\A\d+\Z/) ? param.to_i : find_by_name!(param).id
  end
end
