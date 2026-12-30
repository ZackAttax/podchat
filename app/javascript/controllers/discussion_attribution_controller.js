import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    this.deletedAuthors = new Map()
    this.observer = new MutationObserver(() => this.restoreDeletedLabels())
    this.observer.observe(this.element, { childList: true, subtree: true })
  }

  disconnect() {
    this.observer.disconnect()
  }

  rememberDeletion({ target: stream }) {
    if (!stream.hasAttribute("data-deleted-discussion-author")) return

    this.deletedAuthors.set(stream.target, stream.templateElement.content.textContent)
  }

  restoreDeletedLabels() {
    for (const author of this.element.querySelectorAll("[data-discussion-author][data-deleted-author]")) {
      this.deletedAuthors.set(author.id, author.textContent)
    }

    for (const [id, label] of this.deletedAuthors) {
      const author = document.getElementById(id)
      if (author && this.element.contains(author) && author.textContent !== label) author.textContent = label
    }
  }
}
