import { Controller } from "@hotwired/stimulus"

const INITIAL_RETRY_DELAY = 1000
const MAX_RETRY_DELAY = 30000

export default class extends Controller {
  static targets = ["stream", "comments"]
  static values = { episode: String, url: String }

  connect() {
    this.suspended = false
    this.seenConnection = false
    this.failureDelay = INITIAL_RETRY_DELAY
    this.observer = new MutationObserver(() => this.subscriptionChanged())
    this.observer.observe(this.streamTarget, { attributeFilter: ["connected"] })
    this.subscriptionChanged()
  }

  disconnect() {
    this.observer.disconnect()
    this.suspend()
  }

  suspend() {
    this.suspended = true
    this.cancelRecovery()
  }

  cancelRecovery() {
    clearTimeout(this.retryTimer)
    this.recovery?.controller.abort()
    this.recovery = null
    this.failureDelay = INITIAL_RETRY_DELAY
  }

  subscriptionChanged() {
    this.cancelRecovery()
    if (!this.canRecover) return

    if (this.seenConnection) this.recover()
    this.seenConnection = true
  }

  get canRecover() {
    return !this.suspended && this.element.isConnected &&
      this.hasStreamTarget && this.streamTarget.hasAttribute("connected")
  }

  recordLiveUpdate() {
    if (this.recovery) this.recovery.sawLiveUpdates = true
  }

  preserveExistingPosts(event) {
    const stream = event.target
    const comments = this.commentsTarget
    const target = document.getElementById(stream.target)
    const list = stream.action === "after" ? target?.parentElement : target
    const insertsComment = ["append", "prepend", "after"].includes(stream.action) && list === comments
    const appendsReply = stream.action === "append" && list?.hasAttribute("data-expanded-comment-id") &&
      comments.contains(list)
    if (appendsReply) {
      event.detail.render = (incoming) => {
        if (list.isConnected) mergeOrdered(list, incoming.templateContent, (left, right) => compareIds(left.id, right.id))
      }
      return
    }
    if (!insertsComment) return

    const render = event.detail.render
    event.detail.render = (incoming) => {
      const existingIds = new Set(Array.from(list.children, (comment) => comment.id))
      for (const comment of Array.from(incoming.templateElement.content.children)) {
        if (comment.id && existingIds.has(comment.id)) comment.remove()
      }
      return render(incoming)
    }
  }

  expandedReplies() {
    return new Map(Array.from(
      this.commentsTarget.querySelectorAll("[data-expanded-comment-id]"),
      (list) => [list.dataset.expandedCommentId, list]
    ))
  }

  nextFailureDelay() {
    const delay = this.failureDelay
    this.failureDelay = Math.min(delay * 2, MAX_RETRY_DELAY)
    return delay
  }

  async recover() {
    if (!this.canRecover || this.recovery) return

    const expanded = this.expandedReplies()
    const url = new URL(this.urlValue, window.location.origin)
    for (const id of expanded.keys()) url.searchParams.append("expanded[]", id)

    const request = { controller: new AbortController(), sawLiveUpdates: false }
    this.recovery = request
    let retryDelay

    try {
      const response = await fetch(url, {
        cache: "no-store",
        redirect: "manual",
        signal: request.controller.signal
      })
      if (!this.canRecover || this.recovery !== request) return
      if (!response.ok) {
        if (response.status >= 500) retryDelay = this.nextFailureDelay()
        return
      }

      const template = document.createElement("template")
      template.innerHTML = await response.text()
      if (!this.canRecover || this.recovery !== request) return

      const snapshot = template.content.querySelector("[data-discussion-snapshot]")
      if (snapshot?.dataset.discussionSnapshot !== this.episodeValue) return

      this.mergeSnapshot(snapshot, !request.sawLiveUpdates)
      this.failureDelay = INITIAL_RETRY_DELAY
      // Read again if the socket or an expanded thread changed during the request.
      if (request.sawLiveUpdates || [...this.expandedReplies()].some(([id, list]) => expanded.get(id) !== list)) {
        retryDelay = 250
      }
    } catch (error) {
      if (this.recovery === request && error.name !== "AbortError") retryDelay = this.nextFailureDelay()
    } finally {
      if (this.recovery === request) {
        this.recovery = null
        if (retryDelay && this.canRecover) this.retryTimer = setTimeout(() => this.recover(), retryDelay)
      }
    }
  }

  mergeSnapshot(snapshot, updateCounts) {
    const comments = snapshot.querySelector("[data-discussion-comments]")
    const focused = document.activeElement

    for (const incoming of snapshot.querySelectorAll("[data-discussion-author][data-deleted-author]")) {
      const current = document.getElementById(incoming.id)
      if (current && this.commentsTarget.contains(current)) {
        current.textContent = incoming.textContent
        current.setAttribute("data-deleted-author", "")
      }
    }

    if (updateCounts) {
      for (const comment of comments.children) {
        const linkId = "comment-" + comment.dataset.commentId + "-link-to-replies"
        const current = document.getElementById(linkId)
        const incoming = comment.querySelector("#" + linkId)
        if (current && incoming && this.commentsTarget.contains(current)) {
          current.textContent = incoming.textContent
          if (incoming.dataset.replyCount !== undefined) current.dataset.replyCount = incoming.dataset.replyCount
        }
      }
    }

    mergeOrdered(this.commentsTarget, comments, (left, right) =>
      Number(left.dataset.commentTimestamp) - Number(right.dataset.commentTimestamp) ||
      compareIds(left.dataset.commentId, right.dataset.commentId)
    )

    const expanded = this.expandedReplies()
    for (const replies of snapshot.querySelectorAll("[data-replies-for]")) {
      const current = expanded.get(replies.dataset.repliesFor)
      if (current) mergeOrdered(current, replies, (left, right) => compareIds(left.id, right.id))
    }

    if (focused && this.commentsTarget.contains(focused) && document.activeElement !== focused) {
      focused.focus({ preventScroll: true })
    }
  }
}

function mergeOrdered(list, snapshot, compare) {
  const items = new Map(Array.from(list.children, (item) => [item.id, item]))
  for (const item of snapshot.children) {
    if (!items.has(item.id)) items.set(item.id, item)
  }

  let cursor = list.firstElementChild
  for (const item of [...items.values()].sort(compare)) {
    if (item === cursor) cursor = cursor.nextElementSibling
    else list.insertBefore(item, cursor)
  }
}

function compareIds(left, right) {
  const a = BigInt(left)
  const b = BigInt(right)
  if (a === b) return 0
  return a < b ? -1 : 1
}
