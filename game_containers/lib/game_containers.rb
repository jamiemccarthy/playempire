# The game-containers service: the one process with the Docker socket, which
# creates, runs and removes game containers for Rails (D-20).
#
# It loads no Rails. It ships in the Rails image and runs as its own Kamal role
# (bin/game-containers), and Rails reaches it over HTTP with a shared secret
# (ContainerManager), so nothing here may depend on the application.
require_relative "game_containers/naming"
require_relative "game_containers/docker"
require_relative "game_containers/server"
