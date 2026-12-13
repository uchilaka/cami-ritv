# frozen_string_literal: true

module FooterHelper
  def footer_resource_links
    [
      [
        t('globals.shared.footer.fontawesome_icons'),
        'https://fontawesome.com/search',
      ],
      [
        t('globals.shared.footer.flowbite_blocks'),
        'https://flowbite.com/blocks/',
      ],
      [
        t('globals.shared.footer.flowbite_icons'),
        'https://flowbite.com/icons/',
      ],
      [
        t('globals.shared.footer.component_library'),
        'https://flowbite.com/docs/getting-started/introduction/',
      ],
      [
        t('globals.shared.footer.tailwind_flex'),
        'https://v3.tailwindcss.com/docs/flex',
      ],
      [
        t('globals.shared.footer.tailwind_blocks'),
        'https://tailwindcss.com/plus/ui-blocks',
      ],
      # [
      #   t('globals.shared.footer.mongoid_docs'),
      #   'https://www.mongodb.com/docs/mongoid/8.1/',
      # ],
      [
        t('globals.shared.footer.turbo_handbook'),
        'https://turbo.hotwired.dev/handbook/introduction',
      ],
    ]
  end
end
