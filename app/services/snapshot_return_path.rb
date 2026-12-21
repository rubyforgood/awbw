class SnapshotReturnPath
  PARAM = "organization_snapshot".freeze

  # The path and query of a page on this site, minus the reopen marker; nil for anything else.
  # A full URL counts only when it names this site's host.
  def self.local_path(url, host: nil)
    uri = URI.parse(url.to_s)
    return unless uri.path&.start_with?("/") && !uri.path.start_with?("//")
    return if (uri.host || uri.scheme) && (uri.host != host || %w[http https].exclude?(uri.scheme))

    query = Rack::Utils.parse_nested_query(uri.query).except(PARAM).to_query
    [ uri.path, query.presence ].compact.join("?")
  rescue URI::InvalidURIError
    nil
  end

  def self.reopening(path, organization)
    separator = path.include?("?") ? "&" : "?"
    "#{path}#{separator}#{{ PARAM => organization.id }.to_query}"
  end
end
