require_relative "test_helper"

class ChromeExtensionsTest < Minitest::Test
  ONE_PASSWORD = "aeblfdkhhhdcdjpifhhbdiojplfjncoa"

  def setup
    @home = Pathname(Dir.mktmpdir)
    @file = @home.join("Library/Application Support/Google/Chrome/External Extensions/#{ONE_PASSWORD}.json")
  end

  def teardown
    @home.rmtree
  end

  def test_asks_chrome_to_offer_1password_from_the_web_store
    apply

    assert_equal({"external_update_url" => "https://clients2.google.com/service/update2/crx"}, JSON.parse(@file.read))
  end

  def test_second_run_leaves_the_file_alone
    apply
    before = @file.mtime

    apply

    assert_equal before, @file.mtime
  end

  def test_does_nothing_on_linux
    Setup::ChromeExtensions.new(host: "x86_64-pc-linux-gnu", home_dir: @home).apply

    refute @file.exist?
  end

  private

  def apply
    Setup::ChromeExtensions.new(host: "arm64-apple-darwin27", home_dir: @home).apply
  end
end
