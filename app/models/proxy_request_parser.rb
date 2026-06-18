# frozen_string_literal: true

# Parses kamal-proxy's per-request JSON access logs into clean request hashes.
#
# kamal-proxy logs EVERY request at INFO to its container stdout as one JSON
# object per line, e.g.:
#   {"time":"…","level":"INFO","msg":"Request","host":"blog.acme.com",
#    "method":"GET","path":"/articles","query":"page=2","status":200,
#    "service":"blog-web","target":"10.0.0.4:3000","duration":12534000,
#    "remote_addr":"1.2.3.4","scheme":"https", …}
#
# Only lines with `msg == "Request"` are access entries — the proxy also logs
# startup/cert/RPC lines we skip. `duration` is nanoseconds (int64); we expose
# it as milliseconds. Non-JSON lines (anything that isn't a JSON object) are
# skipped rather than raising.
class ProxyRequestParser
  REQUEST_MSG = "Request"

  class << self
    # @param line [String] one raw log line (the message content)
    # @return [Hash, nil] a request hash, or nil for non-request / non-JSON lines
    def parse(line)
      data = JSON.parse(line)
      return nil unless data.is_a?(Hash) && data["msg"] == REQUEST_MSG

      {
        time:        data["time"],
        method:      data["method"],
        host:        data["host"],
        path:        data["path"],
        query:       data["query"],
        status:      data["status"]&.to_i,
        duration_ms: data["duration"].to_f / 1_000_000.0,
        service:     data["service"],
        target:      data["target"],
        remote_addr: data["remote_addr"],
        scheme:      data["scheme"]
      }
    rescue JSON::ParserError, TypeError
      nil
    end

    # @param raw_messages [Array<String>] raw log message strings (chronological)
    # @return [Array<Hash>] parsed request hashes (non-request lines dropped)
    def parse_lines(raw_messages)
      Array(raw_messages).filter_map { |line| parse(line) }
    end
  end
end
