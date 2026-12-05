"""Record the Sheshbesh demo video with English captions (no voice).

Needs the two local demo devnets from video/serve.sh running first:
    bash video/serve.sh 0 8888 26657   # tables before the recorded moves
    bash video/serve.sh 1 8889 26658   # the same tables after them
then (Windows, Python Playwright + ffmpeg on PATH):
    bash scripts/test.sh -v > build/test-output.txt
    py video/record.py build/test-output.txt build/sheshbesh-demo.mp4

The duel helper is the published page (GitHub Pages), pointed at the local
devnet through its saved settings.
"""
import hashlib
import html
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

W, H = 1280, 720
ROOT = Path(__file__).resolve().parent.parent
BEFORE = "http://127.0.0.1:8888"
AFTER = "http://127.0.0.1:8889"
REALM = "/r/nardy/sheshbesh"
HELPER = "https://emilhuseyn.github.io/sheshbesh/"
ALICE_SECRET = "11" * 32  # the demo seed's chain for Alice in game 4

CAPTION_JS = """
(text) => {
  let el = document.getElementById('__caption');
  if (!el) {
    el = document.createElement('div');
    el.id = '__caption';
    Object.assign(el.style, {
      position: 'fixed', left: '50%', bottom: '26px', transform: 'translateX(-50%)', zIndex: 2147483647,
      maxWidth: '1120px', padding: '13px 22px', borderRadius: '10px', background: 'rgba(28,22,16,0.92)',
      color: '#fbf4e6', font: '600 23px/1.38 system-ui, sans-serif', textAlign: 'center',
      boxShadow: '0 6px 24px rgba(0,0,0,0.35)', pointerEvents: 'none', transition: 'opacity 250ms'
    });
    document.body.appendChild(el);
  }
  el.textContent = text;
  el.style.opacity = text ? '1' : '0';
}
"""

CARD_JS = """
([title, sub, foot]) => {
  let el = document.getElementById('__card');
  if (!title) { if (el) el.remove(); return; }
  if (!el) {
    el = document.createElement('div');
    el.id = '__card';
    Object.assign(el.style, {
      position: 'fixed', inset: '0', zIndex: 2147483646, display: 'flex', flexDirection: 'column',
      alignItems: 'center', justifyContent: 'center', background: '#2b1d12', color: '#fbf4e6',
      font: '700 60px/1.2 Georgia, serif', textAlign: 'center', padding: '40px'
    });
    document.body.appendChild(el);
  }
  el.innerHTML = '';
  const t = document.createElement('div'); t.textContent = title;
  const s = document.createElement('div'); s.textContent = sub || '';
  Object.assign(s.style, { font: '400 27px/1.45 system-ui, sans-serif', marginTop: '26px', color: '#e9d9bd', maxWidth: '1020px' });
  const f = document.createElement('div'); f.textContent = foot || '';
  Object.assign(f.style, { font: '500 21px/1.5 ui-monospace, monospace', marginTop: '34px', color: '#d9a441', whiteSpace: 'pre-line' });
  el.append(t, s, f);
}
"""

MARK_JS = """
(sel) => {
  const el = document.querySelector(sel);
  if (!el) return false;
  el.scrollIntoView({behavior: 'smooth', block: 'center'});
  el.style.outline = '3px solid #d9a441';
  el.style.outlineOffset = '3px';
  el.style.borderRadius = '4px';
  return true;
}
"""


def secs_for(text):
    return max(2.8, len(text.split()) / 3.0 + 0.8)


def caption(page, text, seconds=None):
    page.evaluate(CAPTION_JS, text)
    time.sleep(secs_for(text) if seconds is None else seconds)


def card(page, title, sub, seconds, foot=""):
    page.evaluate(CAPTION_JS, "")
    page.evaluate(CARD_JS, [title, sub, foot])
    time.sleep(seconds)
    page.evaluate(CARD_JS, [None, None, None])


def go(page, url):
    page.goto(url)
    page.wait_for_load_state("networkidle")
    time.sleep(0.4)


def scroll_to(page, selector, pause=1.0):
    page.locator(selector).first.evaluate("el => el.scrollIntoView({behavior: 'smooth', block: 'center'})")
    time.sleep(pause)


def scroll_text(page, text, pause=1.0):
    page.get_by_text(text, exact=False).first.evaluate("el => el.scrollIntoView({behavior: 'smooth', block: 'center'})")
    time.sleep(pause)


def mark(page, selector, pause=0.9):
    if not page.evaluate(MARK_JS, selector):
        raise RuntimeError("not on the page: " + selector)
    time.sleep(pause)


def test_output(log):
    """The PASS lines and package results of a real `bash scripts/test.sh -v` run."""
    out = Path(log).read_text(encoding="utf-8", errors="replace")
    lines = [l for l in out.splitlines() if l.startswith("--- PASS") or l.startswith("ok ") or l.startswith("FAIL")]
    if any(l.startswith("FAIL") for l in lines) or sum(l.startswith("ok ") for l in lines) != 2:
        raise RuntimeError("tests did not pass:\n" + out[-2000:])
    return lines


def terminal_html(lines):
    body = "\n".join(html.escape(l) for l in lines)
    body = re.sub(r"(--- PASS)", r'<span style="color:#7bd88f">\1</span>', body)
    body = re.sub(r"^(ok .*)$", r'<b style="color:#7bd88f">\1</b>', body, flags=re.M)
    return f"""<!doctype html><html><body style="margin:0;background:#1d1a17;color:#e8e2d6;
      font:19px/1.5 ui-monospace,Consolas,monospace;padding:70px 50px">
      <div style="color:#d9a441;margin-bottom:16px">$ bash scripts/test.sh -v</div>
      <pre style="margin:0;column-count:2;column-gap:40px;white-space:pre-wrap">{body}</pre></body></html>"""


def chain_link(secret_hex, k, n=512):
    h = hashlib.sha256(bytes.fromhex(secret_hex)).digest()
    links = {n: h}
    for i in range(n - 1, -1, -1):
        h = hashlib.sha256(h).digest()
        links[i] = h
    return links[k].hex()


def follow(page, selector):
    """Opens a link in this tab even if gnoweb marks it to open a new one."""
    mark(page, selector)
    go(page, page.locator(selector).first.get_attribute("href"))


def run(log, out):
    out = Path(out)
    out.parent.mkdir(parents=True, exist_ok=True)
    tests = test_output(log)
    tmp = Path(tempfile.mkdtemp(prefix="sheshbesh-video-"))
    with sync_playwright() as p:
        browser = p.chromium.launch(channel="chrome")  # the installed Google Chrome
        ctx = browser.new_context(viewport={"width": W, "height": H}, record_video_dir=str(tmp),
                                  record_video_size={"width": W, "height": H}, color_scheme="light", locale="en-US")
        # the helper page keeps its settings in localStorage: point it at the local devnet
        ctx.add_init_script(f"""
          if (location.host === 'emilhuseyn.github.io') {{
            localStorage.setItem('sheshbesh:web', JSON.stringify('{BEFORE}'));
            localStorage.setItem('sheshbesh:realm', JSON.stringify('{REALM}'));
          }}""")
        page = ctx.new_page()
        t_start = time.time()
        go(page, BEFORE + REALM)
        page.evaluate(CARD_JS, ["Sheshbesh", "", ""])
        lead = time.time() - t_start + 0.3

        # 1. title and lobby
        card(page, "Sheshbesh",
             "Backgammon at the tavern, fully on gno.land: a rules-engine package, a realm you play in gnoweb, "
             "and rated duels with dice no player can rig.", 5.0)
        caption(page, "In Baku's courtyards and teahouses the game is nərd, also called şeş-beş: \"six-five\".")
        caption(page, "Recorded on a local gnodev devnet with seeded tables. On the Onyx testnet each step is a transaction you sign in Adena.")
        scroll_text(page, "Tables in play", 1.0)
        caption(page, "The realm's lobby in gnoweb: open duels, tables in play, finished games, the ladder.")

        # 2. practice against the house
        page.evaluate("window.scrollTo({top: 0, behavior: 'smooth'})")
        time.sleep(0.7)
        mark(page, 'a[href*="func=NewPractice"]')
        caption(page, "Practice against the house: one click opens the NewPractice transaction.")
        page.click('a[href*="func=NewPractice"]')
        page.wait_for_load_state("networkidle")
        caption(page, "gnoweb shows the call, ready for the wallet.", 2.8)

        go(page, BEFORE + REALM + ":game/1")
        caption(page, "Alice's table, a few turns in. The board is an SVG drawn by the package, in her own point numbers.")
        scroll_text(page, "Your turn, White", 0.8)
        caption(page, "She rolled 6-1. The coach lists six favourite moves, each one a ready transaction.")
        mark(page, 'a[href*="func=Play&id=1&moves=11%2F5+6%2F5"]')
        page.click('a[href*="func=Play&id=1&moves=11%2F5+6%2F5"]')
        page.wait_for_load_state("networkidle")
        caption(page, "She picks 11/5 6/5: the link fills in Play(1, \"11/5 6/5\") and her wallet signs it.")

        go(page, AFTER + REALM + ":game/1")
        caption(page, "In that one transaction the realm checks her move against every legal play, and the house bot replies.")
        scroll_text(page, "Black 5-6", 0.8)
        caption(page, "Her move and the house's reply are in the record; her next dice are on the board.")
        go(page, AFTER + REALM + ":game/1/plays")
        caption(page, "Or list every legal move, or type your own: 24/18 13/11, bar/22, 6/off.")

        # 3. rated duels: the helper
        go(page, HELPER)
        caption(page, "Rated duels need dice nobody can rig. The duel helper is one static page: no server, no tracking.")
        mark(page, "#open")
        caption(page, "It makes a secret hash chain in your browser; only the chain's end, the commit, goes on chain.")
        page.click("#open")
        page.wait_for_load_state("networkidle")
        time.sleep(0.5)
        caption(page, "OpenDuel(commit, hours per move), filled in by the helper.", 3.0)

        go(page, BEFORE + REALM)
        scroll_text(page, "Open duels", 0.8)
        mark(page, 'a[href*="#join=6"]')
        caption(page, "The opponent joins through the helper too.", 2.6)
        follow(page, 'a[href*="#join=6"]')
        time.sleep(0.8)
        caption(page, "A fresh chain for this game: JoinDuel sends its commit and reveals its first link.")
        page.click('a.btn[href*="func=JoinDuel"]')
        page.wait_for_load_state("networkidle")
        time.sleep(1.6)

        # 4. a move in a duel
        go(page, BEFORE + REALM + ":game/4")
        scroll_text(page, "reveals the next link", 0.8)
        caption(page, "Game 4, Alice to move. Her dice come from the next link of her chain, which only her browser knows.")
        follow(page, 'a[href*="#move=4"]')
        time.sleep(0.8)
        caption(page, "This browser lacks her chain, so she restores it from its backup code.", 3.4)
        scroll_text(page, "Restore a chain from a backup", 0.5)
        page.get_by_text("Restore a chain from a backup").click()
        time.sleep(0.4)
        page.fill("#restore", ALICE_SECRET)
        time.sleep(0.5)
        page.click("#restoreBtn")
        time.sleep(0.8)
        page.reload()
        page.wait_for_load_state("networkidle")
        page.evaluate("window.scrollTo({top: 0, behavior: 'instant'})")
        time.sleep(0.6)
        mark(page, 'a.btn[href*="?reveal="]', 0.4)
        caption(page, "The helper finds her last link and hands over the next one.", 3.0)
        page.click('a.btn[href*="?reveal="]')
        page.wait_for_load_state("networkidle")
        scroll_text(page, "With this link your dice", 0.8)
        caption(page, "The realm checks sha256(new link) against her last link, then rolls from her new link and Bob's last one.")
        caption(page, "Her chain was fixed before the game, so she cannot steer the roll; her link was secret, so Bob could not foresee it.")
        reveal = chain_link(ALICE_SECRET, 4)
        sel = f'a[href*="func=Move&id=4&moves=13%2F8+18%2F17&reveal={reveal}"]'
        mark(page, sel)
        page.click(sel)
        page.wait_for_load_state("networkidle")
        caption(page, "She rolled 5-1 and plays 13/8 18/17*. Reveal and move go in one transaction: no oracle, no second block.")
        go(page, AFTER + REALM + ":game/4")
        caption(page, "Now it is Bob's turn, and his own chain decides his dice.", 3.0)

        # 5. ladder, rules, package
        go(page, BEFORE + REALM)
        scroll_text(page, "Rated duels only", 0.8)
        caption(page, "Results move an Elo ladder (K = 32). Players who stall lose on time; anyone may resign.")
        go(page, BEFORE + REALM + ":rules")
        caption(page, "The rules page spells out the notation and exactly how the dice are made.", 3.4)
        go(page, BEFORE + "/p/nardy/backgammon$source&file=plays.gno")
        caption(page, "Underneath, p/backgammon: a stateless engine any realm can import, with move generation, notation, dice, a bot and the SVG board.")

        # 6. tests
        page.set_content(terminal_html(tests))
        time.sleep(0.4)
        caption(page, "Tested: every rule, full games through the realm's functions, bot self-play...")
        caption(page, "...and 400 positions from an independent Python move generator: the engine finds exactly the same legal moves.")

        card(page, "Sheshbesh",
             "Next: matches to N points, the doubling cube, tournaments.",
             5.0, foot="github.com/emilhuseyn/sheshbesh\nemilhuseyn.github.io/sheshbesh")

        video_path = page.video.path()
        ctx.close()
        browser.close()

    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-ss", f"{lead:.2f}", "-i", str(video_path), "-c:v", "libx264",
                    "-pix_fmt", "yuv420p", "-crf", "20", "-preset", "medium", "-movflags", "+faststart", str(out)], check=True)
    shutil.rmtree(tmp, ignore_errors=True)
    dur = subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(out)],
                         capture_output=True, text=True).stdout.strip()
    print(f"wrote {out} ({dur} s)")


if __name__ == "__main__":
    run(sys.argv[1], sys.argv[2])
