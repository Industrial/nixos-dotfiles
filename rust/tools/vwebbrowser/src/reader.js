// Reader view (src/reader.vlt, src/gtk_edge/reader.rs): the calls the edge
// makes after the bundled Readability.js (src/readability/). Each runs in
// the "vwebbrowser-reader" script world, in one evaluate_javascript call
// with the library before it: nothing is kept between calls.

// Readability's guess whether the page has an article.
function vwbReaderable() {
  return isProbablyReaderable(document)
}

// The page's article as JSON (title, byline, site and the content as a
// tree: a string for a text, [tag, [[name, value], ...], [child, ...]] for
// an element), or null. Readability works on a copy: the page is not
// changed. The tree is plain data; src/reader.vlt decides what of it shows.
function vwbArticle() {
  const MAX_DEPTH = 48
  const MAX_NODES = 50000
  let nodes = 0
  const tree = (node, depth) => {
    nodes += 1
    if (nodes > MAX_NODES) return null
    if (node.nodeType === 3) return node.data
    if (node.nodeType !== 1) return null
    if (depth >= MAX_DEPTH) return node.textContent
    const attrs = Array.from(node.attributes, (a) => [a.name, a.value])
    const kids = []
    for (const child of node.childNodes) {
      const kid = tree(child, depth + 1)
      if (kid !== null) kids.push(kid)
    }
    return [node.localName, attrs, kids]
  }
  const article = new Readability(document.cloneNode(true), {
    serializer: (el) => tree(el, 0),
  }).parse()
  if (!article || !article.content) return null
  return JSON.stringify({
    title: article.title || '',
    byline: article.byline || '',
    site: article.siteName || '',
    content: article.content,
  })
}
