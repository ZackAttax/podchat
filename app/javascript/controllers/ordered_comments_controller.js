import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  insert(event) {
    const stream = event.target
    const list = this.element
    if (stream.action !== "append" || stream.target !== list.id) return

    event.detail.render = (incoming) => {
      if (!list.isConnected) return

      for (const comment of Array.from(incoming.templateContent.children)) {
        if (Array.from(list.children).some((existing) => existing.id === comment.id)) continue

        const next = Array.from(list.children).find((existing) => comesBefore(comment, existing))
        list.insertBefore(comment, next ?? null)
      }
    }
  }
}

function comesBefore(left, right) {
  const timestampDifference = Number(left.dataset.commentTimestamp) - Number(right.dataset.commentTimestamp)
  return timestampDifference < 0 ||
    (timestampDifference === 0 && BigInt(left.dataset.commentId) < BigInt(right.dataset.commentId))
}
