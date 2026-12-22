class SnapshotReturnPath
  HIGHLIGHT = "highlight_organization".freeze

  # The path and query of a page on this site, minus any earlier highlight; nil for anything else.
  # A full URL counts only when it names this site's host.
  def self.local_path(url, host: nil)
    uri = URI.parse(url.to_s)
    return unless uri.path&.start_with?("/") && !uri.path.start_with?("//")
    return if (uri.host || uri.scheme) && (uri.host != host || %w[http https].exclude?(uri.scheme))

    query = Rack::Utils.parse_nested_query(uri.query).except(HIGHLIGHT).to_query
    [ uri.path, query.presence ].compact.join("?")
  rescue URI::InvalidURIError
    nil
  end

  def self.highlighting(path, id, anchor:)
    separator = path.include?("?") ? "&" : "?"
    "#{path}#{separator}#{{ HIGHLIGHT => id }.to_query}##{anchor}"
  end
end
