import { Turbo } from "@hotwired/turbo-rails"

// ApplicationController#keep_redirect_anchor_for_turbo answers an anchored redirect
// with this action, since fetch strips the #fragment from a followed redirect.
Turbo.StreamActions.visit = function () {
  const url = new URL(this.getAttribute("location"), window.location.href)
  const samePage = url.pathname === window.location.pathname && url.search === window.location.search
  Turbo.visit(url.href, { action: samePage ? "replace" : "advance" })
}
