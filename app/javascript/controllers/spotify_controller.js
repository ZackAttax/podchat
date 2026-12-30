import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="spotify"
export default class extends Controller {
  static targets = [ 'episode', 'timestamp', 'timestampLabel', 'textArea' ]
  static values = { uri: String }

  connect() {
    this.initializeEmbed();
  }
  
  async initializeEmbed() {
    try {
      window.onSpotifyIframeApiReady = (IFrameAPI) => {
        const element = this.episodeTarget;
        const options = {
          width: '300',
          height: '200',
          uri: this.uriValue
        };
        const callback = (EmbedController) => {
          const playBackPositionBroadcast = (playbackEvent) => {
            const milliseconds = playbackEvent.data?.position;
            if (!Number.isInteger(milliseconds) || milliseconds < 0 || milliseconds > 2147483647) return;
            if (!this.hasTimestampTarget || this.timestampTarget.dataset.retainDraft === "true") return;

            this.timestampTarget.value = milliseconds;
            const elapsed = Math.floor(milliseconds / 1000);
            const hours = Math.floor(elapsed / 3600);
            const minutes = Math.floor((elapsed % 3600) / 60);
            const seconds = elapsed % 60;
            this.timestampLabelTarget.textContent = [hours, minutes, seconds]
              .map((part) => String(part).padStart(2, "0")).join(":");
          };

          const removePlaybackListener = (eventName, handler) => {
            if (EmbedController._listeners[eventName] && EmbedController._listeners[eventName].length) {
              EmbedController._listeners[eventName] = EmbedController._listeners[eventName].filter(storedHandler => handler !== storedHandler);
              };
            };
          const addPlaybackListener = () => {
            EmbedController.addListener('playback_update', playBackPositionBroadcast);
          } 
    
          
          this.textAreaTarget.addEventListener('focus', () => { removePlaybackListener('playback_update', playBackPositionBroadcast); });
          this.textAreaTarget.addEventListener('blur', addPlaybackListener);
          EmbedController.addListener('playback_update', playBackPositionBroadcast);
        };
        IFrameAPI.createController(element, options, callback);
      };
      
    } catch (error) {
      console.error('Error initializing Spotify Embed:', error);
    }
  }
}
