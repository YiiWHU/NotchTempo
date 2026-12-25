// The standalone WebView renders the same element tree as the Übersicht widget.
const svgElements = new Set(["svg", "path"]);
const svgAttributes = {
  strokeWidth: "stroke-width",
  strokeLinecap: "stroke-linecap",
  strokeLinejoin: "stroke-linejoin"
};

const React = {
  createElement(tag, props, ...children) {
    const node = svgElements.has(tag)
      ? document.createElementNS("http://www.w3.org/2000/svg", tag)
      : document.createElement(tag);
    for (const [key, value] of Object.entries(props || {})) {
      if (key === "key" || value == null) continue;
      if (key === "onClick") {
        node.onclick = value;
      } else if (key === "style") {
        for (const [name, styleValue] of Object.entries(value)) node.style.setProperty(name, styleValue);
      } else if (key.startsWith("aria-")) {
        node.setAttribute(key, String(value));
      } else if (value !== false) {
        const name = svgAttributes[key] || (key === "className" ? "class" : key);
        node.setAttribute(name, value === true ? "" : String(value));
      }
    }
    for (const child of children.flat(Infinity)) {
      if (child != null && typeof child !== "boolean") node.append(child);
    }
    return node;
  }
};

// Keep the CPU dial in the DOM so custom-property transitions run between samples.
function patchNode(current, next) {
  if (current.nodeName !== next.nodeName) {
    current.replaceWith(next);
    return;
  }
  if (current.nodeType === Node.TEXT_NODE) {
    if (current.data !== next.data) current.data = next.data;
    return;
  }
  for (const name of current.getAttributeNames()) {
    if (!next.hasAttribute(name)) current.removeAttribute(name);
  }
  for (const name of next.getAttributeNames()) {
    if (current.getAttribute(name) !== next.getAttribute(name)) {
      current.setAttribute(name, next.getAttribute(name));
    }
  }
  current.onclick = next.onclick;
  const nextChildren = Array.from(next.childNodes);
  for (const [index, child] of nextChildren.entries()) {
    const mounted = current.childNodes[index];
    if (mounted) patchNode(mounted, child);
    else current.append(child);
  }
  while (current.childNodes.length > nextChildren.length) current.lastChild.remove();
}
