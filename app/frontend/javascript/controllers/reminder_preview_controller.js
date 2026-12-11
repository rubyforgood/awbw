import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="reminder-preview"
// Live-updates the reminder email preview as the admin edits the custom message
// and subject. The message target lives inside the server-rendered preview email
// markup (only emitted in preview mode); subjectPreview is the subject line shown
// above the rendered email. The actual send re-sanitizes the message server-side,
// so injecting the raw values here is only for the on-page preview.
export default class extends Controller {
  static targets = ["input", "message", "subjectInput", "subjectPreview", "eventCard", "eventCardToggle", "cardStatus", "ticketButton", "ticketButtonToggle", "ticketStatus", "ceDeadlines", "ceDeadlinesToggle", "ceDeadlinesStatus", "calloutLink", "calloutLinkButton", "calloutLinkLabel", "calloutLinkSelect", "calloutLinkToggle", "calloutLinkFields"]

  inputTargetConnected() {
    this.update()
  }

  messageTargetConnected() {
    this.update()
  }

  subjectInputTargetConnected() {
    this.updateSubject()
  }

  subjectPreviewTargetConnected() {
    this.updateSubject()
  }

  eventCardTargetConnected() {
    this.syncEventCard()
  }

  eventCardToggleTargetConnected() {
    this.syncEventCard()
  }

  ticketButtonTargetConnected() {
    this.syncTicketButton()
  }

  ticketButtonToggleTargetConnected() {
    this.syncTicketButton()
  }

  ceDeadlinesTargetConnected() {
    this.syncCeDeadlines()
  }

  ceDeadlinesToggleTargetConnected() {
    this.syncCeDeadlines()
  }

  calloutLinkTargetConnected() {
    this.updateCalloutLink()
  }

  calloutLinkSelectTargetConnected() {
    this.syncCalloutLink()
  }

  calloutLinkToggleTargetConnected() {
    this.syncCalloutLink()
  }

  update() {
    if (!this.hasMessageTarget || !this.hasInputTarget) return

    const value = this.inputTarget.value.trim()
    this.messageTarget.innerHTML = value
    this.messageTarget.style.display = value ? "" : "none"
  }

  updateSubject() {
    if (!this.hasSubjectPreviewTarget || !this.hasSubjectInputTarget) return

    this.subjectPreviewTarget.textContent = this.subjectInputTarget.value.trim()
  }

  // Action handler. Announces as well as syncing — the connect callbacks use
  // syncEventCard directly so the live region stays silent on page load.
  toggleEventCard() {
    this.syncEventCard()

    if (!this.hasCardStatusTarget || !this.hasEventCardToggleTarget) return

    this.cardStatusTarget.textContent = this.eventCardToggleTarget.checked
      ? "Event details box shown in the email."
      : "Event details box hidden from the email."
  }

  syncEventCard() {
    if (!this.hasEventCardTarget || !this.hasEventCardToggleTarget) return

    this.eventCardTarget.style.display = this.eventCardToggleTarget.checked ? "" : "none"
  }

  // Action handler. Announces as well as syncing — the connect callbacks use
  // syncTicketButton directly so the live region stays silent on page load.
  toggleTicketButton() {
    this.syncTicketButton()

    if (!this.hasTicketStatusTarget || !this.hasTicketButtonToggleTarget) return

    this.ticketStatusTarget.textContent = this.ticketButtonToggleTarget.checked
      ? "View ticket button shown in the email."
      : "View ticket button hidden from the email."
  }

  syncTicketButton() {
    if (!this.hasTicketButtonTarget || !this.hasTicketButtonToggleTarget) return

    this.ticketButtonTarget.style.display = this.ticketButtonToggleTarget.checked ? "" : "none"
  }

  toggleCeDeadlines() {
    this.syncCeDeadlines()

    if (!this.hasCeDeadlinesStatusTarget || !this.hasCeDeadlinesToggleTarget) return

    this.ceDeadlinesStatusTarget.textContent = this.ceDeadlinesToggleTarget.checked
      ? "CE deadlines box shown in the email."
      : "CE deadlines box hidden from the email."
  }

  syncCeDeadlines() {
    if (!this.hasCeDeadlinesTarget || !this.hasCeDeadlinesToggleTarget) return

    this.ceDeadlinesTarget.style.display = this.ceDeadlinesToggleTarget.checked ? "" : "none"
  }

  toggleCalloutLink() {
    this.syncCalloutLink()

    if (this.calloutLinkToggleTarget.checked) this.calloutLinkSelectTarget.focus()
  }

  // A disabled select is neither submitted nor held to `required`, so an unticked
  // callout button sends no pick.
  syncCalloutLink() {
    if (!this.hasCalloutLinkToggleTarget || !this.hasCalloutLinkSelectTarget) return

    const included = this.calloutLinkToggleTarget.checked
    this.calloutLinkSelectTarget.disabled = !included
    if (this.hasCalloutLinkFieldsTarget) this.calloutLinkFieldsTarget.classList.toggle("hidden", !included)
    this.updateCalloutLink()
  }

  // Swaps the preview's "Open …" button to the picked callout (label + the sample
  // registrant's link, both carried on the <option>), or hides it for no pick.
  updateCalloutLink() {
    if (!this.hasCalloutLinkTarget || !this.hasCalloutLinkSelectTarget) return

    const option = this.calloutLinkSelectTarget.selectedOptions[0]
    const label = !this.calloutLinkSelectTarget.disabled && option?.value ? option.dataset.label : ""
    this.calloutLinkTarget.style.display = label ? "" : "none"
    if (!label) return

    if (this.hasCalloutLinkLabelTarget) this.calloutLinkLabelTarget.textContent = label
    if (this.hasCalloutLinkButtonTarget) this.calloutLinkButtonTarget.href = option.dataset.url || "#"
  }
}
