import { TEXT_WIDTH } from "./tokens.ts"

// Escapes text for HTML element content and double- or single-quoted attributes.
export function esc(value: string): string {
  return value
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;")
}

// Only absolute HTTPS and mailto: links are allowed in Repvel email.
export function href(url: string): string {
  if (!/^(https:\/\/|mailto:)[^\s"'<>]+$/.test(url)) {
    throw new Error("Email links must be absolute https:// or mailto: URLs: " + url)
  }
  return esc(url)
}

// Greedy word wrap. Existing line breaks are kept; each line gets `indent`.
export function wrap(value: string, width: number = TEXT_WIDTH, indent = ""): string {
  return value.split("\n").map(paragraph => {
    const lines: string[] = []
    let line = ""
    for (const word of paragraph.split(" ").filter(Boolean)) {
      const next = line ? line + " " + word : word
      if ((indent + next).length > width && line) {
        lines.push(indent + line)
        line = word
      } else {
        line = next
      }
    }
    lines.push(indent + line)
    return lines.join("\n")
  }).join("\n")
}

// Prefixes every non-empty line.
export function indent(value: string, prefix: string): string {
  return value.split("\n").map(line => (line ? prefix + line : line)).join("\n")
}
