# Groups JSON log lines from stdin by level, logger name and the shape of the
# message, and prints the line count and bytes of the 30 largest groups. Prints
# no message beyond its first 60 characters, with IDs and numbers masked.
# Usage: references/log-volume.md.
require "json"

groups = Hash.new { |hash, key| hash[key] = [ 0, 0 ] }
total_lines = 0
total_bytes = 0

$stdin.each_line do |line|
  total_lines += 1
  total_bytes += line.bytesize
  key =
    begin
      entry = JSON.parse(line)
      message = (entry["message"] || entry["msg"]).to_s
      # "Performed FooJob (Job ID: ...) from ..." becomes "Performed FooJob",
      # so every run of a job lands in one group.
      message = message.sub(/\s*\(Job ID:.*\z/m, "")
      path = entry.dig("payload", "path") || entry["path"]
      "#{entry['level']} #{entry['name']} | #{message[0, 60]}#{" path=#{path}" if path}"
    rescue JSON::ParserError
      "(not json) #{line[0, 40]}"
    end
  key = key.gsub(/\h{8,}(-\h+)*/, "X").gsub(/\d+/, "N")
  groups[key][0] += 1
  groups[key][1] += line.bytesize
end

printf "%6s %9s %6s  %s\n", "lines", "bytes", "avg", "level name | message"
printf "%6d %9d %6s  TOTAL\n", total_lines, total_bytes, ""
groups.sort_by { |_, (_, bytes)| -bytes }.first(30).each do |key, (count, bytes)|
  printf "%6d %9d %6d  %s\n", count, bytes, bytes / count, key
end
