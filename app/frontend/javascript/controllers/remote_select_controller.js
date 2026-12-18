import { Controller } from "@hotwired/stimulus";
import TomSelect from "tom-select";

export default class extends Controller {
  static values = {
    model: String,
    exclude: String,
    submitOnChange: Boolean,
    searchIcon: { type: Boolean, default: true },
    transparent: Boolean,
  };

  connect() {
    // TomSelect stamps itself on the element; bail if it's already initialized so
    // a re-connect (Turbo cache restore, cocoon add) can't build a second wrapper
    // + search icon on top of the first.
    if (this.element.tomselect) return;

    const config = {
      valueField: "id",
      labelField: "label",
      searchField: "label",
      score: () => () => 1,
      create: false,
      // Results flagged admin_only (hidden from non-admins) get the admin-only blue wash.
      render: {
        option: (data, escape) => `<div class="${data.admin_only ? "admin-only bg-blue-100" : ""}">${escape(data.label)}</div>`,
        item: (data, escape) => `<div class="${data.admin_only ? "admin-only bg-blue-100" : ""}">${escape(data.label)}</div>`,
      },
      load: (query, callback) => {
        if (!query.length) return callback();

        this.select.clearOptions();
        let url = `/search/${this.modelValue}?q=${encodeURIComponent(query)}`;

        if (this.hasExcludeValue && this.excludeValue) {
          url += `&exclude=${encodeURIComponent(this.excludeValue)}`;
        }
        fetch(url)
          .then((r) => r.json())
          .then((json) => callback(json))
          .catch(() => callback());
      },
    };

    // Opt-in: picking (or clearing with the ✕) submits the owning form, so the
    // selection connects/disconnects via a page reload with no dedicated button.
    // Guarded by `ready` so setting the initial value during construction (which
    // fires onChange) can't auto-submit on load.
    if (this.submitOnChangeValue) {
      config.plugins = { clear_button: { title: "Remove" } };
      config.onChange = () => {
        if (this.ready) this.element.form?.requestSubmit();
      };
    }

    this.select = new TomSelect(this.element, config);
    this.ready = true;
    this.addSearchIcon();
    this.injectStyles();

    // Turbo caches the page snapshot BEFORE disconnect runs, so the cached DOM
    // would otherwise bake in the TomSelect wrapper + injected icon; the next
    // connect then adds a second one. Tear down before caching so the snapshot
    // holds the plain <select>.
    this.beforeCache = () => this.teardown();
    document.addEventListener("turbo:before-cache", this.beforeCache);
  }

  // Inject CSS to remove some default tom-select styles -might be a better way to do this.
  // Gated on an id so repeated connects (Turbo nav, cocoon add, reconnect) don't append duplicates.
  injectStyles() {
    const styleId = "remote-select-styles";
    if (document.getElementById(styleId)) return;
    const style = document.createElement("style");
    style.id = styleId;
    style.textContent = `
      /* Remove border and shadow */
      .ts-control .ts-input,
      .ts-control input {
        border: none !important;
        box-shadow: none !important;
        outline: none !important;
        background: transparent !important;
        padding: 0 !important;           /* Remove padding from input */
        margin: 0 !important;            /* Remove margin if any */
        line-height: 1.5rem !important;  /* Match the line-height of a native input so heights align */
      }
      .remote-select-container {
        position: relative;
        width: 100%;
      }
      .remote-select-container .ts-wrapper {
        width: 100%;
      }
      .remote-select-container .remote-select-icon {
        position: absolute;
        left: 0.75rem;
        top: 50%;
        transform: translateY(-50%);
        color: #9ca3af;
        font-size: 0.875rem;
        line-height: 1;
        pointer-events: none;
        z-index: 1;
      }
      .remote-select-container .ts-control {
        padding-left: 2rem !important;  /* Clear the search icon so it never overlaps the placeholder or value */
      }
      .remote-select-container.remote-select-no-icon .ts-control {
        padding-left: 0 !important;
      }
      .ts-control {
        border: none !important;
        box-shadow: none !important;
        padding: 0 !important;           /* Remove padding from container */
        margin: 0 !important;
        min-height: 1.5rem !important;   /* Match a single line of text so empty state matches selected state */
        line-height: 1.5rem !important;
      }
      .ts-control .item {
        margin: 0 !important;            /* Remove padding/margin from selected items */
        padding: 0 !important;
        line-height: 1.5rem !important;
      }
      /* Opaque white field so colored card backgrounds don't show through */
      .remote-select-container:not(.remote-select-transparent) .ts-wrapper,
      .remote-select-container:not(.remote-select-transparent) .ts-control {
        background-color: #fff !important;
      }
      .remote-select-transparent .ts-wrapper,
      .remote-select-transparent .ts-control {
        background-color: transparent !important;
      }
    `;
    document.head.appendChild(style);
  }

  addSearchIcon() {
    const wrapper = this.select.wrapper;
    if (!wrapper || wrapper.parentElement?.classList.contains("remote-select-container")) return;
    const container = document.createElement("div");
    container.className = "remote-select-container";
    wrapper.parentNode.insertBefore(container, wrapper);
    container.appendChild(wrapper);
    this.container = container;
    container.classList.toggle("remote-select-transparent", this.transparentValue);
    if (!this.searchIconValue) {
      container.classList.add("remote-select-no-icon");
      return;
    }
    const icon = document.createElement("i");
    icon.className = "fa-solid fa-magnifying-glass remote-select-icon";
    icon.setAttribute("aria-hidden", "true");
    container.appendChild(icon);
  }

  // Deselect the current value so the control is ready for the next pick.
  // Used by controllers (e.g. org-toggle) that consume a selection and want
  // to reuse the same search box to add another.
  clear() {
    if (this.select) this.select.clear();
  }

  disconnect() {
    document.removeEventListener("turbo:before-cache", this.beforeCache);
    this.teardown();
  }

  // Destroy TomSelect and remove the wrapper container + injected icon, leaving
  // the original <select> in place so a later connect rebuilds cleanly.
  teardown() {
    if (this.select) {
      this.select.destroy();
      this.select = null;
    }
    if (this.container?.parentNode) {
      if (this.container.contains(this.element)) {
        this.container.parentNode.insertBefore(this.element, this.container);
      }
      this.container.remove();
    }
    this.container = null;
  }
}
