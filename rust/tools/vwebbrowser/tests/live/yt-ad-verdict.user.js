// ==UserScript==
// @name        yt-ad-verdict (TEST ONLY, vwebbrowser #565 harness)
// @match       *://www.youtube.com/*
// @match       *://consent.youtube.com/*
// @run-at      document-end
// ==/UserScript==
// Writes a verdict into the title every 500 ms, so the harness can read it
// from the window title on its private display. Priority, all sticky:
//   YT-AD-SHOWING       #movie_player had class ad-showing, or the player
//                       reported a stitched (SSAP) ad in its debug info
//   YT-ENFORCEMENT      YouTube's anti-adblock dialog appeared
//   YT-ADPLACEMENTS-<n> the most ad entries (adPlacements + adSlots +
//                       playerAds) seen in ytInitialPlayerResponse or the
//                       player's live response (getPlayerResponse)
//   YT-CLEAN            a player response was seen, with none of them
//   YT-NORESPONSE       no player response (yet)
// Then a breakdown: i=initial p/s/pa, l=live p/s/pa, dom=ad DOM nodes,
// hb=adBreakHeartbeatParams present, ssap, st=player state (1 = playing).
// It starts playback muted (pre-rolls only show once the video plays).
// On consent.youtube.com it accepts (EU consent page) and says so.
;(function () {
  if (location.hostname === 'consent.youtube.com') {
    const accept = () => {
      const all = Array.from(
        document.querySelectorAll('button, input[type=submit]'),
      )
      const b = all.find((x) =>
        /accept all|alle akzeptieren|tout accepter|alles accepteren/i.test(
          x.innerText || x.value || x.getAttribute('aria-label') || '',
        ),
      )
      if (b) {
        document.title = 'YT-CONSENT-ACCEPTING'
        b.click()
      } else {
        setTimeout(accept, 500)
      }
    }
    accept()
    return
  }
  let sawAd = false
  let sawSsap = false
  let sawEnforcement = false
  let sawResponse = false
  let most = 0
  let kicked = 0
  let played = false
  const len = (x) => (Array.isArray(x) ? x.length : x ? 1 : 0)
  const counts = (r) =>
    r && typeof r === 'object'
      ? [len(r.adPlacements), len(r.adSlots), len(r.playerAds)]
      : null
  let consented = 0
  const tick = () => {
    // The in-page EU consent dialog (no redirect to consent.youtube.com):
    // accept it, so the session is like a browser that answered it once.
    const bump = document.querySelector(
      'ytd-consent-bump-v2-lightbox, tp-yt-paper-dialog #consent-bump, .eom-buttons',
    )
    if (bump) {
      const b = Array.from(bump.querySelectorAll('button')).find((x) =>
        /accept all|alle akzeptieren|tout accepter|alles accepteren/i.test(
          x.innerText || x.getAttribute('aria-label') || '',
        ),
      )
      if (b) {
        b.click()
        consented++
      }
    }
    const player = document.getElementById('movie_player')
    if (player && player.classList.contains('ad-showing')) sawAd = true
    let ct = -1
    let ps = '-'
    try {
      ct = Math.round(player.getCurrentTime())
      ps = (player.getPlayerResponse().playabilityStatus || {}).status || '-'
    } catch (e) {}
    let state = -9
    try {
      state = player.getPlayerState()
    } catch (e) {}
    if (state === 1) played = true
    if (player && player.playVideo && !played && kicked < 40) {
      try {
        player.mute()
        player.playVideo()
        kicked++
      } catch (e) {}
    }
    try {
      const d =
        player &&
        player.getStatsForNerds &&
        player.getStatsForNerds().debug_info
      if (d && /SSAP, AD/.test(d)) sawSsap = true
    } catch (e) {}
    if (document.querySelector('ytd-enforcement-message-view-model'))
      sawEnforcement = true
    const ipr = window.ytInitialPlayerResponse
    const hb =
      ipr && typeof ipr === 'object' && ipr.adBreakHeartbeatParams ? 1 : 0
    const i = counts(ipr)
    let live = null
    try {
      live = counts(
        player && player.getPlayerResponse && player.getPlayerResponse(),
      )
    } catch (e) {}
    for (const c of [i, live]) {
      if (c) {
        sawResponse = true
        most = Math.max(most, c[0] + c[1] + c[2])
      }
    }
    const dom = document.querySelectorAll(
      '.ytp-ad-module *, .ytp-ad-player-overlay, ytd-ad-slot-renderer, ytd-player-legacy-desktop-watch-ads-renderer',
    ).length
    let token = !sawResponse
      ? 'YT-NORESPONSE'
      : most > 0
        ? `YT-ADPLACEMENTS-${most}`
        : 'YT-CLEAN'
    if (sawEnforcement) token = 'YT-ENFORCEMENT'
    if (sawAd || sawSsap) token = 'YT-AD-SHOWING'
    const t = `${token} [i=${i ? i.join('/') : '-'} l=${live ? live.join('/') : '-'} dom=${dom} hb=${hb} ssap=${sawSsap ? 1 : 0} st=${state} ct=${ct} ps=${ps} c=${consented} ck=${/SOCS=|CONSENT=/.test(document.cookie) ? 1 : 0}]`
    if (document.title !== t) document.title = t
  }
  // Deterministic probes (YouTube serves this logged-out test client no ads
  // at all, even unblocked): an ad-laden player response pushed through the
  // page's own paths, after the page's scriptlets (document start) are in:
  //   jp  JSON.parse of a player response   (uAssets json-prune; Firefox-only, not counted)
  //   sc  assigned to ytInitialPlayerResponse (uAssets set ... undefined)
  // Each is the number of ad keys that survived (0 = pruned).
  const AD = {
    adPlacements: [{ ad: 1 }],
    adSlots: [{ ad: 1 }],
    playerAds: [{ ad: 1 }],
    videoDetails: { videoId: 'probe' },
  }
  const kept = (o) =>
    o
      ? ['adPlacements', 'adSlots', 'playerAds'].filter(
          (k) => o[k] !== undefined,
        ).length
      : 0
  const probe = { jp: '-', sc: '-' }
  try {
    probe.jp = kept(JSON.parse(JSON.stringify(AD)))
  } catch (e) {
    probe.jp = 'E'
  }
  try {
    const before = window.ytInitialPlayerResponse
    window.ytInitialPlayerResponse = JSON.parse(JSON.stringify(AD), (k, v) => v)
    probe.sc = kept(window.ytInitialPlayerResponse)
    window.ytInitialPlayerResponse = before
  } catch (e) {
    probe.sc = 'E'
  }
  const baseTick = tick
  const probedTick = () => {
    baseTick()
    // jp is informational: uAssets prunes JSON.parse on Firefox only (!#if env_firefox).
    const left = typeof probe.sc === 'number' ? probe.sc : 0
    let t = document.title
    if (left > 0 && /^YT-(CLEAN|ADPLACEMENTS)/.test(t)) {
      const real = /^YT-ADPLACEMENTS-(\d+)/.exec(t)
      t = t.replace(
        /^YT-(CLEAN|ADPLACEMENTS-\d+)/,
        `YT-ADPLACEMENTS-${left + (real ? +real[1] : 0)}`,
      )
    }
    t = t.replace(/\]$/, ` jp=${probe.jp} sc=${probe.sc}]`)
    if (document.title !== t) document.title = t
  }
  setInterval(probedTick, 500)
  probedTick()
})()
