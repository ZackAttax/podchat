// Configure your import map in config/importmap.rb. Read more: https://github.com/rails/importmap-rails
import { Turbo } from "@hotwired/turbo-rails"
import "controllers"

Turbo.StreamActions.update_reply_count = function () {
  const count = Number(this.dataset.replyCount)

  // Reply broadcasts follow creates, so a smaller total is from an older snapshot.
  for (const link of this.targetElements) {
    if (count > Number(link.dataset.replyCount)) {
      link.textContent = this.templateContent.textContent
      link.dataset.replyCount = count
    }
  }
}
