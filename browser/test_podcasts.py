"""Test subscriptions against local fixtures and the built service worker."""

from pathlib import Path


def exercise_podcasts(browser, site, kit):
    page = browser.new_page()
    page.set_default_timeout(10000)
    errors, requests = [], []
    page.on("pageerror", lambda err: errors.append(str(err)))
    base = "https://shows.example/"
    audio = (Path(kit) / "media/pulse.mp3").read_bytes()
    xml = f"""<rss><channel>
      <item><title>First &amp; only</title>
        <enclosure url="./first.mp3" type="audio/mpeg" length="{len(audio)}"/></item>
      <item><title>Archive</title><enclosure url="older.mp3" type="audio/mpeg" length="5"/></item>
    </channel></rss>"""

    def serve(route):
        request = route.request
        assert not set(request.all_headers()) & {"cookie", "authorization", "referer"}
        requests.append(request.url)
        assert request.url in {base + "feed.xml", base + "first.mp3"}
        is_feed = request.url.endswith(".xml")
        route.fulfill(body=xml if is_feed else audio, content_type="application/rss+xml" if is_feed else "audio/mpeg",
                      headers={"Access-Control-Allow-Origin": "*"})

    page.route(base + "**", serve)
    page.goto(site)
    page.evaluate("navigator.serviceWorker.ready.then(() => true)")
    page.get_by_text("Saved media, playlists and podcasts", exact=True).click()
    page.select_option("#sources-kind", "feed")
    page.fill("#sources-name", "Forecast")
    page.fill("#sources-url", base + "feed.xml")
    page.click("#sources-save")
    page.wait_for_selector("#podcast-follow")
    assert not requests
    page.check("#podcast-follow")
    page.locator("#offline-list option:nth-child(1)").wait_for(state="attached")
    assert requests == [base+"feed.xml", base+"first.mp3"]
    assert "First & only" in page.locator("#offline-list").text_content()
    page.reload()
    page.get_by_text("Saved media, playlists and podcasts", exact=True).click()
    page.wait_for_selector("#podcast-follow:checked")
    assert len(requests) == 2
    # Move the test clock to the next day in this isolated worker. Browser
    # scheduling and permissions are intentionally outside this smoke test.
    worker = page.context.service_workers[0]
    run = """async () => {
      const ev = new Event('periodicsync');
      let finished;
      ev.tag = 'pleazyng-public-podcasts-v1';
      ev.waitUntil = promise => {finished=promise};
      self.dispatchEvent(ev);
      if (!finished) throw Error('Missing subscription handler');
      await finished;
      return self.hits;
    }"""
    worker.evaluate("""xml => {
      const now = Date.now();
      Date.now = () => now + 86400000;
      self.hits = [];
      self.fetch = async (url, opts) => {
        if (opts.credentials !== 'omit' || opts.redirect !== 'error' || opts.referrerPolicy !== 'no-referrer')
          throw Error('Unexpected request');
        self.hits.push(url);
        if (url.endsWith('/feed.xml')) return new Response(xml);
        return new Response(new Uint8Array(5), {headers:{'Content-Length':'5','Content-Type':'audio/mpeg'}});
      };
    }""", """<feed xmlns="http://www.w3.org/2005/Atom"><entry><title>New episode</title>
        <link href="skip.mp3" rel="alternate"/><link rel="enclosure" href="next.mp3" type="audio/mpeg" length="5"/>
        </entry></feed>""")
    assert worker.evaluate(run) == [base+"feed.xml", base+"next.mp3"]
    page.locator("#offline-list option:nth-child(2)").wait_for(state="attached")
    assert "New episode" in page.locator("#offline-list").text_content()
    assert len(worker.evaluate(run)) == 2
    page.click("#sources-remove")
    page.locator("#sources-list option:nth-child(1)").wait_for(state="detached")
    worker.evaluate("Date.now = () => Number.MAX_SAFE_INTEGER/2")
    assert len(worker.evaluate(run)) == 2
    assert page.locator("#offline-list option").count() == 2
    def atom(route):
        route.fulfill(body='''<feed xmlns="http://www.w3.org/2005/Atom"><entry>
            <title>Atom clip</title><link rel="alternate" href="skip.mp3"/>
            <link rel="enclosure" href="song.mp3" type="audio/mpeg"/></entry></feed>''',
            content_type="application/atom+xml", headers={"Access-Control-Allow-Origin":"*"})
    page.route(base + "atom.xml", atom)
    page.select_option("#sources-kind", "feed")
    page.fill("#sources-name", "Atom")
    page.fill("#sources-url", base + "atom.xml")
    page.locator("#sources-form button").first.click()
    page.locator("#sources-tracks option").first.wait_for(state="attached")
    assert page.locator("#sources-tracks option").all_text_contents() == ["Atom clip"]
    assert not errors, errors
    page.close()
    print("Podcast opt-in, reload, scheduled worker, duplicate suppression and revocation passed")
