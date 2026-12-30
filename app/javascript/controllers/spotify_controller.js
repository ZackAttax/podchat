import { Controller } from "@hotwired/stimulus"

let iframeApi
let iframeScript

function requestIframeApi() {
  if (iframeScript) return

  iframeScript = document.createElement("script")
  iframeScript.src = "https://open.spotify.com/embed/iframe-api/v1"
  iframeScript.async = true
  iframeScript.addEventListener("error", () => {
    iframeScript.remove()
    iframeScript = undefined
    delete window.onSpotifyIframeApiReady
  }, { once: true })

  window.onSpotifyIframeApiReady = (api) => {
    iframeApi = api
    delete window.onSpotifyIframeApiReady
    window.dispatchEvent(new Event("spotify:iframe-api-ready"))
  }
  document.head.append(iframeScript)
}

export default class extends Controller {
  static targets = ["episode", "draft", "timestamp", "timestampLabel", "post", "fallback"]
  static values = { uri: String }

  initialize() {
    this.position = null
  }

  connect() {
    this.connection = new AbortController()
    const { signal } = this.connection
    document.addEventListener("turbo:before-cache", () => this.stopPlayback(), { once: true, signal })

    if (iframeApi) {
      this.createEmbed(signal)
    } else {
      window.addEventListener("spotify:iframe-api-ready", () => this.createEmbed(signal), { once: true, signal })
      requestIframeApi()
    }
  }

  disconnect() {
    this.stopPlayback()
  }

  draftTargetConnected(draft) {
    this.refreshDraft(draft)
  }

  capturePosition() {
    const draft = this.draftTarget
    draft.dataset.composing = "true"
    if (this.position !== null) draft.dataset.timestampCaptured = "true"
  }

  createEmbed(signal) {
    const mount = document.createElement("div")
    this.episodeTarget.append(mount)

    iframeApi.createController(mount, { width: 300, height: 200, uri: this.uriValue }, (embed) => {
      if (signal.aborted) {
        embed.destroy()
        return
      }

      this.embed = embed
      embed.addListener("playback_update", ({ data }) => {
        if (signal.aborted) return

        const position = data?.position
        if (!Number.isInteger(position) || position < 0 || position > 2_147_483_647) return

        this.position = position
        if (this.hasDraftTarget) this.refreshDraft(this.draftTarget)
      })
    })
  }

  stopPlayback() {
    this.connection?.abort()
    this.embed?.destroy()
    this.embed = null
    this.position = null

    if (this.hasEpisodeTarget) this.episodeTarget.replaceChildren()
    if (this.hasDraftTarget) this.refreshDraft(this.draftTarget)
  }

  refreshDraft(draft) {
    if (draft.dataset.timestampCaptured === "true") return

    const positionAvailable = this.position !== null
    this.timestampTarget.value = positionAvailable ? this.position : ""
    this.timestampTarget.disabled = !positionAvailable
    this.postTarget.hidden = !positionAvailable
    this.postTarget.disabled = !positionAvailable
    this.fallbackTarget.hidden = positionAvailable
    this.fallbackTarget.disabled = positionAvailable

    if (!positionAvailable) {
      this.timestampLabelTarget.textContent = "Playback position unavailable"
      return
    }

    // If playback starts mid-draft, capture the first available position.
    if (draft.dataset.composing === "true") draft.dataset.timestampCaptured = "true"

    const elapsed = Math.floor(this.position / 1000)
    const hours = Math.floor(elapsed / 3600)
    const minutes = Math.floor((elapsed % 3600) / 60)
    const seconds = elapsed % 60
    this.timestampLabelTarget.textContent = [hours, minutes, seconds]
      .map((part) => String(part).padStart(2, "0")).join(":")
  }
}
