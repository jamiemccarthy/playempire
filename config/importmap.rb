# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin "empire_directions", to: "empire_directions.js"
pin "empire_mobility", to: "empire_mobility.js"
pin "sea_route", to: "sea_route.js"
pin "command_help_request", to: "command_help_request.js"
pin_all_from "app/javascript/controllers", under: "controllers"
