require "test_helper"

class PodcastComponentTest < ViewComponent::TestCase
  test "renders podcast details" do
    podcast = Struct.new(:id, :name, :images, :description, :external_urls).new(
      "abc", "Sample show", [{ "url" => "/cover.jpg" }], "Description", {}
    )
    render_inline PodcastComponent.new(podcast: podcast)
    assert_text podcast.name
    assert_link "View", href: "/podcasts/show/abc"
  end
end
