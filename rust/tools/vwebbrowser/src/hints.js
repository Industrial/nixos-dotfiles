// Link hints (#497, hints.vlt). The edge runs this in its own script world,
// "vwebbrowser-hints" (gtk_edge/hints.rs): the page's scripts can neither see
// nor call it. It is bundled into the binary, never fetched.
//
// Every call stands alone (nothing is kept between calls): the links are
// the page's visible links in document order, looked up again each time.
// find() answers their addresses, one per line. show(labels, typed) labels
// link i with labels[i], showing only the labels that start with `typed`.
// end(i) removes the labels, clicking link i first when there is one.
globalThis.vwbHints = (() => {
  const visible = (e) => {
    const r = e.getBoundingClientRect()
    return (
      r.width > 0 &&
      r.height > 0 &&
      r.bottom > 0 &&
      r.right > 0 &&
      r.top < innerHeight &&
      r.left < innerWidth &&
      getComputedStyle(e).visibility !== 'hidden'
    )
  }
  const links = () =>
    [...document.querySelectorAll('a[href], area[href]')].filter(visible)
  const clear = () => {
    for (const host of document.querySelectorAll('vwb-hints')) host.remove()
  }
  const find = () => {
    clear()
    return links()
      .map((a) => a.href)
      .join('\n')
  }
  const show = (labels, typed) => {
    clear()
    const all = links()
    // A closed shadow root: the page's styles do not reach the labels.
    const host = document.createElement('vwb-hints')
    const root = host.attachShadow({ mode: 'closed' })
    labels.forEach((label, i) => {
      const link = all[i]
      if (!link || !label.startsWith(typed)) return
      const r = link.getBoundingClientRect()
      const tag = document.createElement('span')
      tag.textContent = label.toUpperCase()
      tag.style.cssText =
        `position:fixed;left:${Math.max(0, r.left)}px;top:${Math.max(0, r.top)}px;` +
        'z-index:2147483647;font:bold 12px/1.3 monospace;color:#000;' +
        'background:#ffd76e;border:1px solid #a07000;border-radius:3px;padding:0 3px'
      root.appendChild(tag)
    })
    document.documentElement.appendChild(host)
    return true
  }
  const end = (i) => {
    clear()
    const link = links()[i]
    if (link) link.click()
    return true
  }
  return { find, show, end }
})()
