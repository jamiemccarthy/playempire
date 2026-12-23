# Pin npm packages by running ./bin/importmap

pin "application"
pin "@hotwired/turbo-rails", to: "turbo.min.js"
pin "@hotwired/stimulus", to: "stimulus.min.js"
pin "@hotwired/stimulus-loading", to: "stimulus-loading.js"
pin "empire_directions", to: "empire_directions.js"
pin "empire_mobility", to: "empire_mobility.js"
pin "background_game", to: "background_game.js"
pin "sea_route", to: "sea_route.js"
pin "command_line_help", to: "command_line_help.js"
pin "play_hours", to: "play_hours.js"
pin_all_from "app/javascript/controllers", under: "controllers"
