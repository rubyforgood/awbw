module OrganizationLinkable
  # Links only where the viewer can open the organization; otherwise the plain name.
  def organization_link(link_class: "hover:underline")
    return if organization.nil?
    return organization.name unless h.allowed_to?(:show?, organization)
    h.link_to(organization.name, h.organization_path(organization), class: link_class, data: { turbo_frame: "_top" })
  end
end
