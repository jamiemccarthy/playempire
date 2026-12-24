Rails.application.routes.draw do
  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check
  # Solid Queue health for the uptime monitor; kept apart from /up, which is
  # Kamal's deploy check and must not fail because of the queue.
  get "up/jobs" => "health/jobs#show", as: :jobs_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Shown to everyone until the launch flag is enabled; see
  # ApplicationController#enforce_launch_gate.
  root "homepage#coming_soon"

  # Signup (3 stages: shared-secret gate -> email verify -> password set)
  scope "/signup", as: :signup do
    get  "new",      to: "signup/signup#new",       as: :new
    post "/",        to: "signup/signup#create",    as: :create
    get  "sent",     to: "signup/signup#sent",      as: :sent
    get  "verify",   to: "signup/signup#verify",    as: :verify
    get  "password", to: "signup/passwords#new",    as: :new_password
    post "password", to: "signup/passwords#create", as: :password
  end

  # Sign in / out
  resource :session, only: [ :new, :create, :destroy ]
  get "logout", to: "sessions#destroyed", as: :logout

  # Forgot / reset password
  resource :password_reset, only: [ :new, :create, :edit, :update ] do
    get :sent, on: :collection
  end

  # The message board (D-42). Reading is open to anyone; posting needs a
  # session. Categories -> threads -> posts, Markdown bodies.
  namespace :forum do
    resources :categories, only: [ :index, :show ] do
      resources :threads, only: [ :new, :create, :show ] do
        resources :posts, only: [ :create ]
      end
    end
  end

  # Friendly 429
  get "rate_limited", to: "errors#rate_limited", as: :rate_limited

  # Playing a game: the transcript page, and the input that feeds it. The
  # output comes back over Action Cable, not in the response to the input.
  # The signed-in player's own account: display name and record (D-65).
  resource :account, only: %i[show update]

  # Where a signed-in player lands: the games they can play or join.
  get "games", to: "games#index", as: :games
  # Any signed-in player creates a game, within caps (D-85). These come before
  # games/:game_name, which would otherwise take "new" as a game's name.
  get  "games/new", to: "games#new", as: :new_game
  post "games",     to: "games#create"
  # No game can have this name: a name can't hold an underscore.
  get  "games/name_check", to: "game_name_checks#show", as: :game_name_check
  get "games/:game_name", to: "games#show", as: :game

  scope "games/:game_name", as: :game do
    # A country's one free rename. Both verbs share the path, so only the GET
    # names it.
    get  "rename",     to: "renames#new",  as: :rename
    post "rename",     to: "renames#create"

    get  "play",       to: "plays#show",   as: :play
    post "play/input", to: "plays#create", as: :play_input
    get  "play/transcript", to: "transcripts#show", as: :play_transcript
    post "play/seen",  to: "seen#create",  as: :play_seen
    post "play/checklist_dismissal", to: "checklist_dismissals#create", as: :play_checklist_dismissal
    post "play/sector_table_view", to: "sector_table_views#create", as: :play_sector_table_view
    get  "away_headlines", to: "away_headlines#show", as: :away_headlines
    post "route_preview", to: "route_previews#create", as: :route_preview
    get  "distribution_routes", to: "distribution_routes#show", as: :distribution_routes

    # Messages between countries, stored and moderated in Rails (D-40).
    get  "messages",          to: "messages#index",       as: :messages
    post "messages",          to: "messages#create"
    post "messages/read",     to: "messages#mark_read",   as: :messages_mark_read
    post "messages/pause_alerts", to: "messages#toggle_pause_alerts", as: :message_pause_alerts
    post "messages/mask",     to: "messages#toggle_mask", as: :message_mask

    # Blocking a sender (D-41). One pair of users, permanent across games.
    post "messages/:id/block",   to: "blocks#create",  as: :message_block
    post "messages/:id/unblock", to: "blocks#destroy", as: :message_unblock

    # Reporting a message, captured at report time (D-41).
    post "messages/:id/report",  to: "reports#create", as: :message_report

    # Reserving a seat in a game that has not started yet.
    resource :reservation, only: %i[create destroy], as: :game_reservation

    # Taking a free country in a running game, until one leaves sanctuary (D-64).
    post "join", to: "joins#create", as: :join

    # The player who created the game ends it (D-85).
    post "ending", to: "game_endings#create", as: :ending

    get  "command_help", to: "command_help#show", as: :command_help

    get  "map",        to: "maps#show",    as: :map
    get  "nation",     to: "nations#show", as: :nation
    get  "news_relations", to: "news_relations#show", as: :news_relations

    get  "snapshots",     to: "snapshots#index", as: :snapshots
    get  "snapshots/:turn", to: "snapshots#show", as: :snapshot

    get  "timeline", to: "timelines#show", as: :timeline
    # The whole history as JSON, which the replay plays.
    get  "movie", to: "movies#show", as: :movie

    # A cached animated slice, served as an image (D-42); gated by the shared
    # history-visibility rule.
    get  "slices/:id", to: "slices#show", as: :slice
  end

  # The gateway process posts each session's output here, and asks for per-game
  # connection details. Server-to-server on the private network, authenticated
  # by a shared secret, and deliberately outside the launch gate — see
  # Internal::EmpireOutputsController and Internal::GamesController.
  namespace :internal do
    post "games/:game_name/countries/:country/output",
         to: "empire_outputs#create", as: :empire_country_output
    get "games/:game_name/connection",
        to: "games#connection", as: :game_connection
  end

  # Dev / prod-but-flag-gated debug endpoint — see app/controllers/debug/sessions_controller.rb
  namespace :debug do
    resource :session, only: :show
  end

  # Manual — Empire's player manual, generated from the empserver .t sources.
  # Works signed out; see ManualController.
  get "manual", to: "manual#index", as: :manual
  get "manual/:name", to: "manual#show", as: :manual_page

  # Who made Empire, the version played here, and its license.
  get "credits", to: "credits#show", as: :credits

  # Admin — requires a signed-in admin. Non-admins get 404.
  namespace :admin do
    root "dashboard#index", as: :root
    get "moderation", to: "moderation#index", as: :moderation
    post "moderation/resolve", to: "moderation#resolve", as: :moderation_resolve
    resources :games, only: %i[index new create show destroy] do
      member do
        post :start
        post :stop
        post :finish
        get :nations
        get :schedule, to: "games#edit_schedule"
        patch :schedule, to: "games#update_schedule"
      end
    end
    resources :categories, only: %i[index new create destroy]
    resources :users, only: %i[index edit update]

    mount MissionControl::Jobs::Engine, at: "/jobs"
  end
end
