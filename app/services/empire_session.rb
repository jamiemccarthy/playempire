# One Empire session, as the gateway describes it.
#
# The gateway answers with a JSON object; this gives that object a name and a
# vocabulary so nothing downstream has to know the key spellings or what a null
# `awaiting` means.
#
# `awaiting` is the part that matters beyond opening the session. It says what
# the server is waiting for, which decides how the next line the player sends
# will be read: at a command prompt the line is an Empire command, and while a
# command is running it is the answer to a question that command asked. Both
# arrive through the same input box and look alike, so this is the only thing
# that tells them apart.
class EmpireSession
  COMMAND = "command"
  ARGUMENT = "argument"

  def self.from_gateway(payload) = new(payload)

  attr_reader :payload

  def initialize(payload)
    @payload = payload || {}
  end

  def id = payload["id"]
  def game = payload["game"]
  def country = payload["country"]
  def phase = payload["phase"]

  # "command", "argument", or nil while a command is running and the server is
  # not waiting for anything at all.
  def awaiting = payload["awaiting"]

  def awaiting_command? = awaiting.to_s == COMMAND
  def awaiting_argument? = awaiting.to_s == ARGUMENT

  # A command is running and has asked nothing, so the server will not read a
  # line sent now.
  def busy? = awaiting.nil?

  # At an argument prompt: the question the running command asked, and the
  # first word of that command as the player typed it. Nil otherwise, and nil
  # from a gateway too old to report them.
  def question = payload["question"]
  def running_command = payload["command"]

  # What the server is waiting for, as empire/outputs/_prompt takes it.
  def prompt = { type: awaiting_argument? ? ARGUMENT : COMMAND, text: question, command: running_command }

  # BTUs left at the last command prompt; nil before the first one.
  def btus = payload["btus"]

  def playing? = phase.to_s == "playing"
end
