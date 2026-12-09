class PetsController < ApplicationController
  rescue_from Neopets::CustomPets::PetNotFound, with: :pet_not_found
  rescue_from Neopets::CustomPets::DownloadError, with: :pet_download_error
  rescue_from Pet::ModelingDisabled, with: :modeling_disabled
  rescue_from Pet::UnexpectedDataFormat, with: :unexpected_data_format

  def load
    raise Neopets::CustomPets::PetNotFound unless params[:name]
    @pet, points = load_and_contribute(params[:name])
    
    respond_to do |format|
      format.html do
        path = destination + "?" + @pet.wardrobe_query
        redirect_to path
      end
      
      format.json do
        render :json => {:points => points, :query => @pet.wardrobe_query}
      end
    end
  end
  
  protected

  # If another request models the same new records while we're loading ours
  # (e.g. a double-submitted form, or two pets wearing the same new item), our
  # insert can hit a unique index. By then their records exist, so loading the
  # pet again picks them up. Try once more, then give up.
  def load_and_contribute(name)
    attempts = 0
    begin
      pet = Pet.load(name)
      [pet, contribute(current_user, pet)]
    rescue ActiveRecord::RecordNotUnique
      attempts += 1
      retry if attempts < 2
      raise
    end
  end

  def contribute(user, pet)
    if user.present?
      points = user.contribute! pet
    else
      pet.save!
      points = true
    end
    points
  end
  
  def destination
    if request.get?
      wardrobe_path
    else
      root_path
    end
  end
  
  def pet_not_found
    pet_load_error :long_message => t('pets.load.not_found'),
                   :status => :not_found
  end
  
  def pet_download_error(e)
    Rails.logger.warn e.message
    Rails.logger.warn e.backtrace.join("\n")
    pet_load_error :long_message => t('pets.load.pet_download_error'),
      :status => :gateway_timeout
  end
  
  def pet_load_error(options)
    respond_to do |format|
      format.html do
        # Only send folks back to a URL on this site. (The origin is untrusted
        # input, and scanners like to probe it.)
        path = url_from(params[:origin]) || root_path
        path += "?" + {name: params[:name]}.to_query
        redirect_to path, :alert => options[:long_message]
      end

      format.json do
        render :json => options[:long_message], :status => options[:status]
      end
    end
  end

  def modeling_disabled
    pet_load_error long_message: t('pets.load.modeling_disabled'),
      status: :forbidden
  end

  def unexpected_data_format
    pet_load_error long_message: t('pets.load.unexpected_data_format'),
      status: :internal_server_error
  end
end
