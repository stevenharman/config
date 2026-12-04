require_relative "test_helper"

class ChromeExtensionsTest < Minitest::Test
  ONE_PASSWORD = "aeblfdkhhhdcdjpifhhbdiojplfjncoa"

  def setup
    Setup::Report.reset
    @home = Pathname(Dir.mktmpdir)
    @chrome = @home.join("Library/Application Support/Google/Chrome")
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

  def test_warns_and_carries_on_when_macos_blocks_chromes_folder
    support = @home.join("Library/Application Support").tap(&:mkpath)
    support.chmod(0o500)

    out, _ = capture_io { apply }

    refute @file.exist?
    assert_match(/Chrome/, out)
    assert Setup::Report.items.any? { |line, _| line.include?("Chrome Web Store") }
  ensure
    support&.chmod(0o700)
  end

  def test_skips_when_chrome_already_has_1password
    @chrome.join("Profile 1/Extensions/#{ONE_PASSWORD}/8.11.0_0").mkpath

    out, _ = capture_io { apply }

    refute @file.exist?
    assert_empty out
  end

  # Without Full Disk Access, macOS keeps the terminal out of Chrome's folder,
  # so setup can't tell whether 1Password is there: say so, but don't nag.
  def test_only_a_note_when_it_cannot_look_inside_chromes_folder
    @chrome.mkpath
    @chrome.chmod(0o000)

    out, _ = capture_io { apply }

    assert_match(/Couldn't check Chrome/, out)
    assert_empty Setup::Report.items
  ensure
    @chrome.chmod(0o700)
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
