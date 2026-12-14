// vwebbrowser (#819): the relay between a page and the browser for WebAuthn.
//
// It runs at document start, in the top frame only, in a script world of the
// browser's own (src/webauthn.vlt, WORLD). The browser's script message
// handler exists in that world and in no other, so no page script and no
// frame can post to it; and the built-ins used here are this world's own,
// which no page script can touch. This is the only code that reaches the
// browser.
//
// It listens for the page shim's request (src/webauthn.js) on the document,
// and posts it with what THIS world sees of the document: its origin
// (`self.origin`, "null" for a sandboxed or otherwise opaque one) and
// whether it is a secure context. The browser takes the request only when
// that origin is the one of the page the tab committed last, so a document
// the tab has left cannot pass a late request off as the next page's. The
// request itself stays the page's word and is treated as such.
;(function () {
  'use strict'
  if (window.top !== window) return
  const handlers = window.webkit && window.webkit.messageHandlers
  const handler = handlers && handlers['__VWB_HANDLER__']
  if (!handler) return
  const EVENT = '__VWB_EVENT__'
  const REFUSED = '{"ok":false,"error":"NotAllowedError"}'
  document.addEventListener(EVENT + '-request', (event) => {
    const detail = event.detail
    if (typeof detail !== 'string' || detail.length > 70000) return
    const cut = detail.indexOf('\n')
    if (cut < 1 || cut > 64) return
    const id = detail.slice(0, cut)
    const answer = (text) =>
      document.dispatchEvent(
        new CustomEvent(EVENT + '-reply', {
          detail: id + '\n' + (typeof text === 'string' ? text : REFUSED),
        }),
      )
    handler
      .postMessage(
        JSON.stringify({
          origin: String(self.origin),
          secure: self.isSecureContext === true,
          body: detail.slice(cut + 1),
        }),
      )
      .then(answer, () => answer(REFUSED))
  })
})()
