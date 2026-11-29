// Procedural cosmetic filters (src/cosmetic.vlt), in the isolated world
// "vwebbrowser-cosmetic": adblock's JSON for `#?#` rules, each a chain of
// operators (a CSS selector, then :has-text, :upward, ...) and an optional
// action (the default hides). Applied when the document is parsed, then again
// whenever the page changes, at most once per animation frame.
function vwbProcedural(filters) {
  const pattern = (arg) => {
    const m = /^\/(.*)\/([imsu]*)$/.exec(arg)
    if (m) {
      try {
        return new RegExp(m[1], m[2])
      } catch (e) {
        return null
      }
    }
    return null
  }
  const matcher = (arg) => {
    const re = pattern(arg)
    return re ? (s) => re.test(s) : (s) => s.includes(arg)
  }
  const pair = (arg) => {
    const i = arg.indexOf(arg.startsWith('/') ? '/:' : ':')
    if (arg.startsWith('/') && i > 0) {
      return [arg.slice(0, i + 1), arg.slice(i + 2).trim()]
    }
    return i < 0 ? [arg, ''] : [arg.slice(0, i).trim(), arg.slice(i + 1).trim()]
  }
  const unquoted = (s) => s.replace(/^"(.*)"$/, '$1')
  const all = (root, sel) => {
    try {
      return Array.from(root.querySelectorAll(sel))
    } catch (e) {
      return []
    }
  }
  const css = (pseudo) => (nodes, arg) => {
    const [prop, value] = pair(arg)
    const test = matcher(unquoted(value))
    return nodes.filter((n) =>
      test(getComputedStyle(n, pseudo).getPropertyValue(prop)),
    )
  }
  const ops = {
    'css-selector': (nodes, arg, first) => {
      if (first) return all(document, arg)
      if (/^\s*[>+~ ]/.test(arg)) {
        return nodes.flatMap((n) => all(n, ':scope' + arg))
      }
      return nodes.filter((n) => {
        try {
          return n.matches(arg)
        } catch (e) {
          return false
        }
      })
    },
    'has-text': (nodes, arg) => {
      const test = matcher(arg)
      return nodes.filter((n) => test(n.textContent || ''))
    },
    'matches-attr': (nodes, arg) => {
      const [k, v] = arg.split('=').map((s) => unquoted(s.trim()))
      const name = matcher(k)
      const value = matcher(v || '')
      return nodes.filter((n) =>
        Array.from(n.attributes).some(
          (a) => name(a.name) && (v === undefined || value(a.value)),
        ),
      )
    },
    'matches-css': css(null),
    'matches-css-before': css('::before'),
    'matches-css-after': css('::after'),
    'matches-path': (nodes, arg) =>
      matcher(arg)(location.pathname + location.search) ? nodes : [],
    'min-text-length': (nodes, arg) =>
      nodes.filter((n) => (n.textContent || '').length >= Number(arg)),
    upward: (nodes, arg) =>
      nodes
        .map((n) => {
          if (/^\d+$/.test(arg)) {
            let up = n
            for (let i = 0; up && i < Number(arg); i++) up = up.parentElement
            return up
          }
          try {
            return n.parentElement && n.parentElement.closest(arg)
          } catch (e) {
            return null
          }
        })
        .filter((n) => n),
    xpath: (nodes, arg, first) =>
      (first ? [document] : nodes).flatMap((n) => {
        try {
          const r = document.evaluate(
            arg,
            n,
            null,
            XPathResult.ORDERED_NODE_SNAPSHOT_TYPE,
            null,
          )
          const out = []
          for (let i = 0; i < r.snapshotLength; i++) {
            const node = r.snapshotItem(i)
            if (node.nodeType === 1) out.push(node)
          }
          return out
        } catch (e) {
          return []
        }
      }),
  }
  const matched = (chain) => {
    let nodes = []
    chain.forEach((op, i) => {
      const f = ops[op.type]
      nodes = f ? f(nodes, op.arg, i === 0) : []
    })
    return Array.from(new Set(nodes))
  }
  const act = (node, action) => {
    if (!action) {
      node.style.setProperty('display', 'none', 'important')
    } else if (action.type === 'remove') {
      node.remove()
    } else if (action.type === 'remove-attr') {
      node.removeAttribute(action.arg)
    } else if (action.type === 'remove-class') {
      node.classList.remove(action.arg)
    } else if (action.type === 'style') {
      action.arg.split(';').forEach((d) => {
        const [prop, value] = pair(d)
        if (prop && value) {
          node.style.setProperty(
            prop,
            value.replace(/!important$/, '').trim(),
            'important',
          )
        }
      })
    }
  }
  const apply = () => {
    for (const filter of filters) {
      for (const node of matched(filter.selector || []))
        act(node, filter.action)
    }
  }
  let queued = false
  const later = () => {
    if (queued) return
    queued = true
    requestAnimationFrame(() => {
      queued = false
      apply()
    })
  }
  apply()
  new MutationObserver(later).observe(document.documentElement, {
    childList: true,
    subtree: true,
    characterData: true,
  })
}
