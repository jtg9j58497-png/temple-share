"""Render the homepage locally, without login, app requests or real member data."""
import re
import tempfile
from functools import partial
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from threading import Thread
from pathlib import Path
from selenium import webdriver

root = Path(__file__).resolve().parents[1]
pilot = root / "pilot"
html = (pilot / "connected-test.html").read_text()
layout = html[html.index("/* Resolve proportional desktop sizes"):html.index("/* Temporary, opt-in layout")]
html = re.sub(r"<script\b[^>]*>.*?</script>", "", html, flags=re.S)
html = html.replace("</body>", "<script>" + layout + "</script></body>")
# Simulate browsers that discard entire selector lists containing :has().
legacy = html.replace(":has(", ":unsupported-selector(").replace('type="image/webp"', 'type="image/unsupported"')
legacy = legacy.replace("image-set(", "unsupported-image-set(").replace("not (background:color-mix", "not (background:unsupported-mix")
legacy = legacy.replace(":is(.ts-why, .ts-guide)", ":unsupported-selector(.ts-why, .ts-guide)")
measure = """
const q = s => document.querySelector(s);
const box = s => q(s).getBoundingClientRect();
const logo = q('.ts-logo img');
const mark = q('.ts-logo');
const symbol = getComputedStyle(mark, '::after');
const action = q('.ts-cards button.action');
return {
 markWidth:mark.getBoundingClientRect().width, markHeight:mark.getBoundingClientRect().height,
 mastheadPadding:[parseFloat(getComputedStyle(q(".ts-masthead-inner")).paddingTop),parseFloat(getComputedStyle(q(".ts-masthead-inner")).paddingBottom)],
 lettering:logo.getBoundingClientRect().width, symbol:symbol.width, art:symbol.backgroundImage, horizon:getComputedStyle(mark).backgroundImage,
 rows:new Set(Array.from(document.querySelectorAll('nav button.navbtn'), b => b.offsetTop)).size,
 slots:Array.from(document.querySelectorAll('nav > .sr-only'), s => getComputedStyle(s).position),
 logo:logo.naturalWidth, png:logo.currentSrc.endsWith('temple-logo.png'),
 photo:getComputedStyle(q('.ts-hero-image'),'::before').backgroundImage.includes('entrance.jpg'),
 quoteColor:getComputedStyle(q('.ts-hero-quote p')).color,
 attributionColor:getComputedStyle(q('.ts-hero-quote a')).color,
 quoteSize:parseFloat(getComputedStyle(q('.ts-hero-quote p')).fontSize),
 quoteLines:Math.round(box('.ts-hero-quote p').height / parseFloat(getComputedStyle(q('.ts-hero-quote p')).lineHeight)),
 eyebrow:!!q('.ts-hero-eyebrow'),
 attributionSize:parseFloat(getComputedStyle(q('.ts-hero-quote a')).fontSize),
 fill:getComputedStyle(action).backgroundImage !== 'none',
 hero:box('.ts-hero').height, title:getComputedStyle(q('#home-title')).fontSize,
 edges:['nav button:first-of-type','nav button:last-of-type','.ts-hero','.ts-cards > :first-child','.ts-cards > :last-child'].map((sel,i) => [box(sel).left,box(sel).right]),
 why:box('.ts-why > summary').bottom, mode:q('.ts-home').dataset.fit || 'normal',
 cards:box('.ts-cards').bottom, intro:getComputedStyle(q('.ts-hero-intro')).fontSize,
 end:action.getBoundingClientRect().bottom,
 overflow:document.documentElement.scrollWidth-innerWidth,
 fits:box('.ts-hero-quote').bottom <= box('.ts-hero').bottom
};
"""
cutoffs = []
with tempfile.TemporaryDirectory(dir=pilot) as tmp:
    path = Path(tmp)
    server = ThreadingHTTPServer(("127.0.0.1", 0), partial(SimpleHTTPRequestHandler, directory=str(root)))
    Thread(target=server.serve_forever, daemon=True).start()
    for browser in ("Chrome", "Firefox"):
        options = getattr(webdriver, browser + "Options")()
        options.add_argument("-headless" if browser == "Firefox" else "--headless=new")
        with getattr(webdriver, browser)(options=options) as driver:
            for old, page in [(False, html), (True, legacy)]:
                # Preserve relative asset paths, with a fixed viewport independent of OS chrome.
                # Separate fixture URLs; caching must not reuse the modern page for legacy QA.
                fixture = f"home-{old}.html"
                (path / fixture).write_text(page.replace("<head>", '<head><base href="../">', 1))
                for width, height in [(1363, 1100), (1440, 900), (1536, 864), (1366, 768), (1280, 800), (1363, 936), (1280, 720), (920, 760), (390, 844)]:
                    frame = path / f"{width}-{height}-{old}.html"
                    frame.write_text(f'<iframe width="{width}" height="{height}" src="{fixture}"></iframe>')
                    driver.get(f"http://127.0.0.1:{server.server_port}/{frame.relative_to(root)}")
                    driver.switch_to.frame(0)
                    driver.execute_async_script("document.fonts.ready.then(arguments[0].bind(null, true))")
                    m = driver.execute_script(measure)
                    print(browser, old, width, height, m, flush=True)
                    assert m["rows"] == (1 if width >= 768 else 2)
                    assert m["slots"] == ["absolute"] * 4 and m["logo"] and m["fits"]
                    assert m["overflow"] <= 1 and m["fill"]
                    assert m["quoteColor"] == "rgb(255, 255, 255)" and m["attributionColor"] == "rgb(246, 214, 170)", m
                    assert m["quoteSize"] <= 17.7 and 12 <= m["attributionSize"] <= 15.3, m
                    assert not m["eyebrow"], m
                    expected = driver.execute_script("""
                      const rem = parseFloat(getComputedStyle(document.documentElement).fontSize);
                      return Math.min(18.5*rem, Math.max(12.5*rem, innerWidth*.25))
                    """)
                    expected *= .765 if width >= 768 else 1
                    assert abs(m["lettering"] - expected) < 1
                    assert abs(m["markHeight"] - expected * 278 / 840) < 1
                    assert "temple-horizon-original.png" in m["horizon"] and m["art"] == "none"
                    assert m["horizon"].count("linear-gradient(") == 4, m
                    assert abs(m["mastheadPadding"][0]-m["mastheadPadding"][1]) < .2, m
                    if width >= 768:
                        assert min(m["mastheadPadding"]) >= 5, m
                    if old:
                        why = driver.find_element("css selector", ".ts-why > summary")
                        arrow = "return getComputedStyle(arguments[0], '::after').transform"
                        closed = driver.execute_script(arrow, why)
                        assert closed != "none" and why.size["width"] <= 305
                        driver.execute_script("arguments[0].click()", why)
                        assert driver.execute_script(arrow, why) != closed
                        assert driver.find_element("css selector", ".ts-why-content").is_displayed()
                        driver.execute_script("arguments[0].click()", why)
                        assert not driver.find_element("css selector", ".ts-why-content").is_displayed()
                        if width >= 768:
                            assert driver.execute_script("""
                              return [...document.querySelectorAll('nav button.navbtn')].every(b => {
                                const icon = b.querySelector('.ts-nav-icon').getBoundingClientRect();
                                const btn = b.getBoundingClientRect();
                                const label = b.querySelector('.ts-nav-label');
                                return Math.abs(icon.left+icon.width/2-btn.left-btn.width/2)<2 &&
                                  parseFloat(getComputedStyle(label).paddingTop)>=3 &&
                                  label.getBoundingClientRect().top >= icon.top+icon.height/2;
                              });
                            """)
                        assert m["png"] and m["photo"]
                    if width >= 768:
                        first, last, hero, share, trade = m["edges"]
                        assert max(abs(first[0]-hero[0]), abs(last[1]-hero[1]),
                                   abs(share[0]-hero[0]), abs(trade[1]-hero[1])) < 1, m
                    if width >= 920:
                        if not m["cards"] < m["why"] <= height:
                            cutoffs.append((browser, old, width, height, m["why"]))
                    if width in (1363, 390) and height in (1100, 844):
                        widths = driver.execute_script("""
                          const probe = document.createElement('div');
                          probe.style.cssText = 'position:fixed;left:-10000px;top:0;width:320px';
                          document.body.append(probe);
                          const types = ['Baptism and Confirmation','Initiatory','Endowment','Sealing to Parents','Sealing to Spouse'];
                          const result = [];
                          for (const classes of ['cardline name-card compact-name-card simplified-ordinance-card', 'cardline name-card batch-name-card']) {
                            const card = document.createElement('article');
                            card.className = classes;
                            probe.append(card);
                            for (const type of types) {
                              const label = document.createElement('p');
                              label.className = 'ordinance-label';
                              label.style.cssText = 'border:2px solid purple;font-family:var(--sans);font-weight:500';
                              label.textContent = type;
                              card.append(label);
                              const b = label.getBoundingClientRect(), c = card.getBoundingClientRect();
                              result.push({width:b.width,center:Math.abs((b.left+b.right-c.left-c.right)/2),overflow:label.scrollWidth-label.clientWidth});
                            }
                          }
                          probe.remove();
                          return result;
                        """)
                        expected = driver.execute_script("return 14 * parseFloat(getComputedStyle(document.documentElement).fontSize)")
                        assert all(abs(o["width"]-expected)<1 and o["center"]<1 and o["overflow"]<=1 for o in widths), widths
                    if height == 1100:
                        tall = m
                    if height == 936:
                        assert m["title"] == tall["title"] and m["intro"] == tall["intro"]

assert not cutoffs, cutoffs
