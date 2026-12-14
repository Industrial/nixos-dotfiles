// vwebbrowser (#819): WebAuthn for USB security keys.
//
// WebKitGTK gives a page neither PublicKeyCredential nor
// navigator.credentials, so this defines both, at document start, in the
// page's own world, in the top frame only (src/webauthn.vlt). create() and
// get() go to the browser as JSON; the browser decides the origin, checks
// the RP ID, builds the client data and talks to the key. Nothing the page
// could forge here is trusted there.
//
// TOKEN marks a request as this script's. It lives in this closure only:
// no function the page can reach has it in its source text, and everything
// used after the page's scripts may have run (JSON, Promise, the handler's
// postMessage, typed arrays) is taken here, before they do.
;(function () {
  'use strict'
  const TOKEN = '__VWB_TOKEN__'
  const handlers = window.webkit && window.webkit.messageHandlers
  const handler = handlers && handlers['__VWB_HANDLER__']
  if (!handler || window.top !== window) return
  const post = handler.postMessage.bind(handler)
  const stringify = JSON.stringify
  const parse = JSON.parse
  const P = Promise
  const U8 = Uint8Array
  const isView = ArrayBuffer.isView
  const AB = ArrayBuffer
  const fromCharCode = String.fromCharCode
  const b2a = window.btoa.bind(window)
  const a2b = window.atob.bind(window)
  const define = Object.defineProperty
  const freeze = Object.freeze
  const DOMEx = DOMException
  const TypeErr = TypeError

  const error = (name, message) =>
    name === 'TypeError' ? new TypeErr(message) : new DOMEx(message, name)

  // BufferSource -> base64url, and back to an ArrayBuffer.
  const enc = (source) => {
    let bytes
    if (source instanceof AB) bytes = new U8(source)
    else if (isView(source)) bytes = new U8(source.buffer, source.byteOffset, source.byteLength)
    else throw new TypeErr('a BufferSource is required')
    let text = ''
    for (let i = 0; i < bytes.length; i++) text += fromCharCode(bytes[i])
    return b2a(text).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '')
  }
  const dec = (text) => {
    if (text === null || text === undefined) return null
    const plain = a2b(text.replace(/-/g, '+').replace(/_/g, '/'))
    const bytes = new U8(plain.length)
    for (let i = 0; i < plain.length; i++) bytes[i] = plain.charCodeAt(i)
    return bytes.buffer
  }
  // A JSON-form buffer is base64url text already.
  const bytesOf = (v) => (typeof v === 'string' ? v : enc(v))

  const named = (list) =>
    list === undefined || list === null
      ? undefined
      : Array.prototype.map.call(list, (c) => ({ type: c.type, id: bytesOf(c.id) }))

  // The options, with only the members the browser reads, buffers as text.
  const creation = (o) => ({
    rp: { id: o.rp && o.rp.id, name: o.rp && o.rp.name },
    user: {
      id: bytesOf(o.user.id),
      name: o.user.name,
      displayName: o.user.displayName,
    },
    challenge: bytesOf(o.challenge),
    pubKeyCredParams: Array.prototype.map.call(o.pubKeyCredParams || [], (p) => ({
      type: p.type,
      alg: p.alg,
    })),
    timeout: o.timeout,
    excludeCredentials: named(o.excludeCredentials),
    authenticatorSelection: o.authenticatorSelection && {
      authenticatorAttachment: o.authenticatorSelection.authenticatorAttachment,
      residentKey: o.authenticatorSelection.residentKey,
      requireResidentKey: o.authenticatorSelection.requireResidentKey,
      userVerification: o.authenticatorSelection.userVerification,
    },
    attestation: o.attestation,
    extensions: o.extensions && { credProps: o.extensions.credProps },
  })
  const request = (o) => ({
    challenge: bytesOf(o.challenge),
    timeout: o.timeout,
    rpId: o.rpId,
    allowCredentials: named(o.allowCredentials),
    userVerification: o.userVerification,
    extensions: o.extensions && { appid: o.extensions.appid },
  })

  const tag = (object, name) =>
    define(object, Symbol.toStringTag, { value: name, configurable: true })

  class AuthenticatorResponse {
    constructor() {
      throw new TypeErr('Illegal constructor')
    }
  }
  class AuthenticatorAttestationResponse extends AuthenticatorResponse {}
  class AuthenticatorAssertionResponse extends AuthenticatorResponse {}
  class Credential {
    constructor() {
      throw new TypeErr('Illegal constructor')
    }
  }
  class PublicKeyCredential extends Credential {
    static isUserVerifyingPlatformAuthenticatorAvailable() {
      return P.resolve(false)
    }
    static isConditionalMediationAvailable() {
      return P.resolve(false)
    }
    static getClientCapabilities() {
      return P.resolve({
        conditionalCreate: false,
        conditionalGet: false,
        hybridTransport: false,
        passkeyPlatformAuthenticator: false,
        userVerifyingPlatformAuthenticator: false,
        relatedOrigins: false,
        signalAllAcceptedCredentials: false,
        signalCurrentUserDetails: false,
        signalUnknownCredential: false,
        'extension:appid': true,
        'extension:credProps': true,
      })
    }
    static parseCreationOptionsFromJSON(o) {
      const out = Object.assign({}, o)
      out.challenge = dec(o.challenge)
      out.user = Object.assign({}, o.user, { id: dec(o.user.id) })
      if (o.excludeCredentials)
        out.excludeCredentials = o.excludeCredentials.map((c) =>
          Object.assign({}, c, { id: dec(c.id) }),
        )
      return out
    }
    static parseRequestOptionsFromJSON(o) {
      const out = Object.assign({}, o)
      out.challenge = dec(o.challenge)
      if (o.allowCredentials)
        out.allowCredentials = o.allowCredentials.map((c) =>
          Object.assign({}, c, { id: dec(c.id) }),
        )
      return out
    }
  }
  tag(AuthenticatorResponse.prototype, 'AuthenticatorResponse')
  tag(AuthenticatorAttestationResponse.prototype, 'AuthenticatorAttestationResponse')
  tag(AuthenticatorAssertionResponse.prototype, 'AuthenticatorAssertionResponse')
  tag(Credential.prototype, 'Credential')
  tag(PublicKeyCredential.prototype, 'PublicKeyCredential')

  const value = (object, name, v) =>
    define(object, name, { value: v, enumerable: true, configurable: true })

  // The browser's answer as the objects a page expects.
  const credentialOf = (answer) => {
    const c = answer.credential
    const r = c.response
    const clientDataJSON = dec(r.clientDataJSON)
    const authenticatorData = dec(r.authenticatorData)
    let response
    let json
    if (answer.create) {
      response = Object.create(AuthenticatorAttestationResponse.prototype)
      const publicKey = dec(r.publicKey)
      value(response, 'clientDataJSON', clientDataJSON)
      value(response, 'attestationObject', dec(r.attestationObject))
      value(response, 'getTransports', () => r.transports.slice())
      value(response, 'getAuthenticatorData', () => authenticatorData)
      value(response, 'getPublicKey', () => publicKey)
      value(response, 'getPublicKeyAlgorithm', () => r.publicKeyAlgorithm)
      json = {
        clientDataJSON: r.clientDataJSON,
        authenticatorData: r.authenticatorData,
        transports: r.transports.slice(),
        publicKeyAlgorithm: r.publicKeyAlgorithm,
        attestationObject: r.attestationObject,
      }
      if (r.publicKey) json.publicKey = r.publicKey
    } else {
      response = Object.create(AuthenticatorAssertionResponse.prototype)
      value(response, 'clientDataJSON', clientDataJSON)
      value(response, 'authenticatorData', authenticatorData)
      value(response, 'signature', dec(r.signature))
      value(response, 'userHandle', dec(r.userHandle))
      json = {
        clientDataJSON: r.clientDataJSON,
        authenticatorData: r.authenticatorData,
        signature: r.signature,
      }
      if (r.userHandle) json.userHandle = r.userHandle
    }
    const extensions = c.clientExtensionResults || {}
    const credential = Object.create(PublicKeyCredential.prototype)
    value(credential, 'id', c.id)
    value(credential, 'rawId', dec(c.id))
    value(credential, 'type', 'public-key')
    value(credential, 'authenticatorAttachment', c.authenticatorAttachment)
    value(credential, 'response', response)
    value(credential, 'getClientExtensionResults', () => parse(stringify(extensions)))
    value(credential, 'toJSON', () => ({
      id: c.id,
      rawId: c.id,
      type: 'public-key',
      authenticatorAttachment: c.authenticatorAttachment,
      response: json,
      clientExtensionResults: parse(stringify(extensions)),
    }))
    return freeze(credential)
  }

  // One request to the browser: the token, a line break, the JSON.
  const ask = (message) => post(TOKEN + '\n' + stringify(message))

  const ceremony = (type, options, signal) =>
    new P((resolve, reject) => {
      if (signal && signal.aborted) {
        reject(signal.reason || error('AbortError', 'The operation was aborted.'))
        return
      }
      let message
      try {
        message = { type, options: type === 'create' ? creation(options) : request(options) }
      } catch (e) {
        reject(error('TypeError', 'The options are not valid.'))
        return
      }
      let aborted = false
      if (signal)
        signal.addEventListener(
          'abort',
          () => {
            aborted = true
            ask({ type: 'cancel' })
            reject(signal.reason || error('AbortError', 'The operation was aborted.'))
          },
          { once: true },
        )
      ask(message).then(
        (text) => {
          if (aborted) return
          let answer
          try {
            answer = parse(text)
          } catch (e) {
            answer = null
          }
          if (answer && answer.ok) resolve(credentialOf(answer))
          else
            reject(
              error(
                (answer && answer.error) || 'NotAllowedError',
                'The operation either timed out or was not allowed.',
              ),
            )
        },
        () => {
          if (!aborted)
            reject(error('NotAllowedError', 'The operation either timed out or was not allowed.'))
        },
      )
    })

  const container = {
    create(options) {
      if (!options || !options.publicKey)
        return P.reject(error('NotSupportedError', 'Only publicKey credentials can be created.'))
      return ceremony('create', options.publicKey, options.signal)
    },
    get(options) {
      if (!options || !options.publicKey)
        return P.reject(error('NotSupportedError', 'Only publicKey credentials can be requested.'))
      if (options.mediation === 'conditional')
        return P.reject(error('NotSupportedError', 'Conditional mediation is not supported.'))
      return ceremony('get', options.publicKey, options.signal)
    },
    store() {
      return P.reject(error('NotSupportedError', 'Credentials cannot be stored.'))
    },
    preventSilentAccess() {
      return P.resolve()
    },
  }
  tag(container, 'CredentialsContainer')
  freeze(container)

  const global = (name, v) =>
    define(window, name, { value: v, writable: true, configurable: true, enumerable: false })
  global('PublicKeyCredential', PublicKeyCredential)
  global('AuthenticatorResponse', AuthenticatorResponse)
  global('AuthenticatorAttestationResponse', AuthenticatorAttestationResponse)
  global('AuthenticatorAssertionResponse', AuthenticatorAssertionResponse)
  if (!('Credential' in window)) global('Credential', Credential)
  define(Navigator.prototype, 'credentials', {
    get: () => container,
    enumerable: true,
    configurable: true,
  })
})()
