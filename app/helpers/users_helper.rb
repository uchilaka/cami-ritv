# frozen_string_literal: true

module UsersHelper
  def avatar_url(_user)
    # TODO: Create a metadata (aliased as profile) field in the user model
    #   and store the image_url there
    return profile_image_url if user_signed_in? && profile_image_url.present?

    image_url 'person-default.svg'
  end

  def profile_image_url
    @profile_image_url ||= current_user.profile['image_url']
  end

  # The upcased first character of the user's first name, or nil when there
  # is no name to take it from.
  def avatar_initial(user)
    user&.given_name.to_s.strip[0]&.upcase
  end

  # The profile toggle in the navbar: the user's photo when they have one,
  # else a letter avatar from their first name, else the generic silhouette.
  def profile_avatar_tag
    if user_signed_in? && profile_image_url.blank? && (initial = avatar_initial(current_user))
      return content_tag(
        :span, initial,
        role: 'img', 'aria-label': 'user photo',
        class: 'flex items-center justify-center w-8 h-8 rounded-full bg-brand-700 ' \
               'text-white text-sm font-semibold select-none'
      )
    end

    image_tag avatar_url(current_user), class: 'w-8 h-8 rounded-full', alt: 'user photo'
  end
end
