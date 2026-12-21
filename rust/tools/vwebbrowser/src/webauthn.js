// vwebbrowser (#819): WebAuthn for USB security keys.
//
// WebKitGTK gives a page neither PublicKeyCredential nor
// navigator.credentials, so this defines both, at document start, in the
// page's own world, in the top frame only (src/webauthn.vlt). create() and
// get() go out as JSON; the browser decides the origin, checks the RP ID,
// builds the client data and talks to the key.
//
// This script is the page's API and nothing more: it runs among the page's
// own scripts, so NOTHING here is trusted, and it cannot reach the browser.
// It hands a request to src/webauthn-relay.js, which runs in a script world
// of the browser's own, as a DOM event on the document, and gets the answer
// back the same way. Whatever a page does to this script, or to the
// built-ins it uses, it can only ask what it could ask anyway.
;(function () {
  'use strict'
  if (window.top !== window) return
  const EVENT = '__VWB_EVENT__'
  const doc = document
  const listen = doc.addEventListener.bind(doc)
  const unlisten = doc.removeEventListener.bind(doc)
  const dispatch = doc.dispatchEvent.bind(doc)
  const Custom = CustomEvent
  const random = Math.random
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
    else if (isView(source))
      bytes = new U8(source.buffer, source.byteOffset, source.byteLength)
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
      : Array.prototype.map.call(list, (c) => ({
          type: c.type,
          id: bytesOf(c.id),
        }))

  // The options, with only the members the browser reads, buffers as text.
  const creation = (o) => ({
    rp: { id: o.rp && o.rp.id, name: o.rp && o.rp.name },
    user: {
      id: bytesOf(o.user.id),
      name: o.user.name,
      displayName: o.user.displayName,
    },
    challenge: bytesOf(o.challenge),
    pubKeyCredParams: Array.prototype.map.call(
      o.pubKeyCredParams || [],
      (p) => ({
        type: p.type,
        alg: p.alg,
      }),
    ),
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

  // The objects a ceremony gives the page are shaped as a browser's own:
  // their state is out of reach (here, in a WeakMap), their attributes are
  // getters and their methods are on the prototypes, and the objects are
  // not frozen. Pages count on it: @github/webauthn-json, which GitHub's
  // sign-in uses, does `credential.toJSON = ...` on what get() resolves
  // with, and in a module (strict mode) that throws if `toJSON` is a
  // read-only property of the object itself (#819 follow-up).
  const slots = new WeakMap()
  const call = Function.prototype.call
  const slotGet = call.bind(WeakMap.prototype.get)
  const slotSet = call.bind(WeakMap.prototype.set)
  const slot = (self, key) => {
    const state = slotGet(slots, self)
    if (state === undefined) throw new TypeErr('Illegal invocation')
    return state[key]
  }
  const made = (proto, state) => {
    const object = Object.create(proto)
    slotSet(slots, object, state)
    return object
  }
  const getters = (proto, names) =>
    names.forEach((name) =>
      define(proto, name, {
        get() {
          return slot(this, name)
        },
        enumerable: true,
        configurable: true,
      }),
    )
  const methods = (proto, table) =>
    Object.keys(table).forEach((name) =>
      define(proto, name, {
        value: table[name],
        writable: true,
        enumerable: true,
        configurable: true,
      }),
    )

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
  tag(
    AuthenticatorAttestationResponse.prototype,
    'AuthenticatorAttestationResponse',
  )
  tag(
    AuthenticatorAssertionResponse.prototype,
    'AuthenticatorAssertionResponse',
  )
  tag(Credential.prototype, 'Credential')
  tag(PublicKeyCredential.prototype, 'PublicKeyCredential')

  getters(Credential.prototype, ['id', 'type'])
  getters(PublicKeyCredential.prototype, [
    'rawId',
    'response',
    'authenticatorAttachment',
  ])
  methods(PublicKeyCredential.prototype, {
    getClientExtensionResults() {
      return parse(stringify(slot(this, 'extensions')))
    },
    toJSON() {
      return parse(stringify(slot(this, 'json')))
    },
  })
  getters(AuthenticatorResponse.prototype, ['clientDataJSON'])
  getters(AuthenticatorAttestationResponse.prototype, ['attestationObject'])
  methods(AuthenticatorAttestationResponse.prototype, {
    getTransports() {
      return slot(this, 'transports').slice()
    },
    getAuthenticatorData() {
      return slot(this, 'authenticatorData')
    },
    getPublicKey() {
      return slot(this, 'publicKey')
    },
    getPublicKeyAlgorithm() {
      return slot(this, 'publicKeyAlgorithm')
    },
  })
  getters(AuthenticatorAssertionResponse.prototype, [
    'authenticatorData',
    'signature',
    'userHandle',
  ])

  // The browser's answer as the objects a page expects.
  const credentialOf = (answer) => {
    const c = answer.credential
    const r = c.response
    const clientDataJSON = dec(r.clientDataJSON)
    const authenticatorData = dec(r.authenticatorData)
    let response
    let json
    if (answer.create) {
      response = made(AuthenticatorAttestationResponse.prototype, {
        clientDataJSON,
        attestationObject: dec(r.attestationObject),
        transports: r.transports.slice(),
        authenticatorData,
        publicKey: dec(r.publicKey),
        publicKeyAlgorithm: r.publicKeyAlgorithm,
      })
      json = {
        clientDataJSON: r.clientDataJSON,
        authenticatorData: r.authenticatorData,
        transports: r.transports.slice(),
        publicKeyAlgorithm: r.publicKeyAlgorithm,
        attestationObject: r.attestationObject,
      }
      if (r.publicKey) json.publicKey = r.publicKey
    } else {
      response = made(AuthenticatorAssertionResponse.prototype, {
        clientDataJSON,
        authenticatorData,
        signature: dec(r.signature),
        userHandle: dec(r.userHandle),
      })
      json = {
        clientDataJSON: r.clientDataJSON,
        authenticatorData: r.authenticatorData,
        signature: r.signature,
      }
      if (r.userHandle) json.userHandle = r.userHandle
    }
    const extensions = c.clientExtensionResults || {}
    return made(PublicKeyCredential.prototype, {
      id: c.id,
      type: 'public-key',
      rawId: dec(c.id),
      authenticatorAttachment: c.authenticatorAttachment,
      response,
      extensions,
      json: {
        id: c.id,
        rawId: c.id,
        type: 'public-key',
        authenticatorAttachment: c.authenticatorAttachment,
        response: json,
        clientExtensionResults: extensions,
      },
    })
  }

  // One request to the relay: an id of this script's own, a line break,
  // the JSON. The answer is the event with the same id.
  let asked = 0
  const ask = (message) =>
    new P((resolve) => {
      asked += 1
      const id = asked + '-' + String(random()).slice(2)
      const heard = (event) => {
        const detail = event.detail
        if (
          typeof detail !== 'string' ||
          detail.slice(0, id.length + 1) !== id + '\n'
        )
          return
        unlisten(EVENT + '-reply', heard)
        resolve(detail.slice(id.length + 1))
      }
      listen(EVENT + '-reply', heard)
      dispatch(
        new Custom(EVENT + '-request', {
          detail: id + '\n' + stringify(message),
        }),
      )
    })

  const ceremony = (type, options, signal) =>
    new P((resolve, reject) => {
      if (signal && signal.aborted) {
        reject(
          signal.reason || error('AbortError', 'The operation was aborted.'),
        )
        return
      }
      let message
      try {
        message = {
          type,
          options: type === 'create' ? creation(options) : request(options),
        }
      } catch (e) {
        reject(error('TypeError', 'The options are not valid.'))
        return
      }
      let aborted = false
      // Answered already (refused at once, say): an abort after that takes
      // nothing back, least of all another call's ceremony.
      let settled = false
      if (signal)
        signal.addEventListener(
          'abort',
          () => {
            if (settled) return
            aborted = true
            ask({ type: 'cancel' })
            reject(
              signal.reason ||
                error('AbortError', 'The operation was aborted.'),
            )
          },
          { once: true },
        )
      ask(message).then(
        (text) => {
          settled = true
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
            reject(
              error(
                'NotAllowedError',
                'The operation either timed out or was not allowed.',
              ),
            )
        },
      )
    })

  const container = {
    create(options) {
      if (!options || !options.publicKey)
        return P.reject(
          error(
            'NotSupportedError',
            'Only publicKey credentials can be created.',
          ),
        )
      return ceremony('create', options.publicKey, options.signal)
    },
    get(options) {
      if (!options || !options.publicKey)
        return P.reject(
          error(
            'NotSupportedError',
            'Only publicKey credentials can be requested.',
          ),
        )
      if (options.mediation === 'conditional')
        return P.reject(
          error('NotSupportedError', 'Conditional mediation is not supported.'),
        )
      return ceremony('get', options.publicKey, options.signal)
    },
    store() {
      return P.reject(
        error('NotSupportedError', 'Credentials cannot be stored.'),
      )
    },
    preventSilentAccess() {
      return P.resolve()
    },
  }
  tag(container, 'CredentialsContainer')
  freeze(container)

  const global = (name, v) =>
    define(window, name, {
      value: v,
      writable: true,
      configurable: true,
      enumerable: false,
    })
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
